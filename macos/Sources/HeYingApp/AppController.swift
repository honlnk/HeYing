import AppKit
import Combine
import HeYingCore

/// 采集生命周期依赖的可注入抽象。生产环境直接使用真实实现；
/// 测试注入假实现以确定性验证「开始 / 停止采集」确实作用于系统资源。
protocol KeyEventMonitoring: AnyObject {
    var onKeyEvent: ((PhysicalKeyEvent) -> Void)? { get set }
    var onMouseClick: (() -> Void)? { get set }
    var isRunning: Bool { get }
    @discardableResult func start() -> Bool
    func stop()
}
extension KeyEventMonitor: KeyEventMonitoring {}

protocol FrontmostAppMonitoring: AnyObject {
    var onChange: ((String?) -> Void)? { get set }
    func start()
    func stop()
    func refresh()
}
extension FrontmostAppMonitor: FrontmostAppMonitoring {}

protocol InputSourceMonitoring: AnyObject {
    var onChange: ((InputSourceKind) -> Void)? { get set }
    func start()
    func stop()
    func refresh()
}
extension InputSourceMonitor: InputSourceMonitoring {}

protocol PermissionMonitoring: AnyObject {
    var isGranted: Bool { get }
    var onGrantedChange: ((Bool) -> Void)? { get set }
    func request()
    func openSystemSettings()
    func startPolling()
    func stopPolling()
}
extension InputMonitoringPermission: PermissionMonitoring {}

@MainActor
final class AppController: ObservableObject {
    enum PanelTransition: Equatable {
        case open(PanelLevel)
        case switchLevel(PanelLevel)
        case close
    }

    let settingsStore: SettingsStore
    let rimeManager: RimePluginManager

    @Published private(set) var snapshot: FusionSnapshot
    @Published private(set) var rimeStatus: RimePluginStatus
    @Published private(set) var permissionGranted: Bool
    @Published private(set) var ipcError: String?
    /// 未生效的全局快捷键及其原因，按动作分别报告；空字典表示三项全部生效或已清空。
    @Published private(set) var hotkeyFailures: [HotkeyAction: HotkeyRegistrationFailure] = [:]
    @Published private(set) var tapError: String?
    @Published private(set) var panelVisible: Bool = false
    @Published private(set) var panelLevel: PanelLevel

    private(set) var fusion: InputFusion
    let ipcService: IPCService

    private let permission: any PermissionMonitoring
    private let keyMonitor: any KeyEventMonitoring
    private let frontmostMonitor: any FrontmostAppMonitoring
    private let inputSourceMonitor: any InputSourceMonitoring
    private let hotkeyManager: HotkeyManager
    private let wakeNotificationCenter: NotificationCenter
    private let ipcQueue = DispatchQueue(label: "com.honlnk.heying.ipc.lifecycle")
    private let ownBundleID: String

    private var tickTimer: Timer?
    private var tickInterval: TimeInterval = 1.0
    private var settingsCancellable: AnyCancellable?
    private var wakeObserver: NSObjectProtocol?
    private var ipcGeneration = 0
    private var started = false
    private var lastHotkeyAssignments: [HotkeyAssignment]?
    /// 当前是否允许采集。与 fusion 的 paused/blacklisted 同步，作为异步事件的同步闸门。
    private(set) var isCollecting = false

    init(
        settingsStore: SettingsStore = SettingsStore(),
        ipcService: IPCService = IPCService(),
        rimeManager: RimePluginManager = .production(),
        permission: any PermissionMonitoring = InputMonitoringPermission(),
        keyMonitor: any KeyEventMonitoring = KeyEventMonitor(),
        frontmostMonitor: any FrontmostAppMonitoring = FrontmostAppMonitor(),
        inputSourceMonitor: any InputSourceMonitoring = InputSourceMonitor(),
        hotkeyManager: HotkeyManager = HotkeyManager(),
        wakeNotificationCenter: NotificationCenter = NSWorkspace.shared.notificationCenter
    ) {
        let ownBundleID = Bundle.main.bundleIdentifier ?? "com.honlnk.heying"
        var configuration = FusionConfiguration(settings: settingsStore.settings)
        configuration.blacklist.insert(ownBundleID)
        let fusion = InputFusion(
            configuration: configuration,
            now: HeYingClock.now,
            inputSourceKind: InputSourceMonitor.currentKind(),
            missingPermission: !permission.isGranted
        )

        self.settingsStore = settingsStore
        self.rimeManager = rimeManager
        self.ownBundleID = ownBundleID
        self.fusion = fusion
        self.snapshot = fusion.snapshot()
        self.rimeStatus = rimeManager.status(runtimeConnected: false)
        self.permissionGranted = permission.isGranted
        self.permission = permission
        self.keyMonitor = keyMonitor
        self.frontmostMonitor = frontmostMonitor
        self.inputSourceMonitor = inputSourceMonitor
        self.hotkeyManager = hotkeyManager
        self.wakeNotificationCenter = wakeNotificationCenter
        self.ipcService = ipcService
        self.panelLevel = settingsStore.settings.panelLevel
    }

    var isPaused: Bool { snapshot.paused }
    var currentHintMode: HintMode { fusion.configuration.hintMode }

    func start() {
        guard !started else { return }
        started = true
        configureCallbacks()

        frontmostMonitor.start()
        inputSourceMonitor.start()
        permission.startPolling()
        registerHotkeys(settingsStore.settings)
        observeSettings()
        observeWake()

        _ = fusion.handle(.rimeAvailabilityChanged(installed: rimeManager.pluginInstalled))
        _ = fusion.handle(.permissionChanged(granted: permissionGranted))

        let initial = settingsStore.settings
        if initial.hasCompletedOnboarding && initial.panelVisible {
            panelLevel = initial.panelLevel
            panelVisible = true
            startTickTimer()
            syncCollectionLifecycle()
            publish(fusion.snapshot(), force: true)
            onPanelTransition?(.open(panelLevel))
        } else {
            panelVisible = false
            syncCollectionLifecycle()
            publish(fusion.snapshot(), force: true)
        }
    }

    func stop() {
        guard started else { return }
        started = false
        panelVisible = false
        isCollecting = false
        tickTimer?.invalidate()
        tickTimer = nil
        settingsCancellable?.cancel()
        settingsCancellable = nil
        if let wakeObserver {
            wakeNotificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
        permission.stopPolling()
        keyMonitor.stop()
        frontmostMonitor.stop()
        inputSourceMonitor.stop()
        hotkeyManager.unregisterAll()
        lastHotkeyAssignments = nil
        hotkeyFailures = [:]
        ipcGeneration += 1
        ipcQueue.sync {
            self.ipcService.stop()
        }
        settingsStore.persist()
    }

    /// 面板开关动作：关闭时唤起指定级别；同级再按关闭并停止采集；另一级别直接切换不中断采集。
    func togglePanel(_ level: PanelLevel) {
        if !panelVisible {
            showPanel(level)
        } else if panelLevel == level {
            closePanelAndStopCollection()
        } else {
            switchPanel(to: level)
        }
    }

    /// 显式唤起指定面板，从空白历史开始并按权限 / 黑名单 / 手动暂停决定是否采集。
    func showPanel(_ level: PanelLevel) {
        guard !panelVisible else {
            if panelLevel != level {
                switchPanel(to: level)
            }
            return
        }
        panelLevel = level
        panelVisible = true
        persistPanelState()

        frontmostMonitor.refresh()
        inputSourceMonitor.refresh()
        let currentPermission = permission.isGranted
        if currentPermission != permissionGranted {
            permissionGranted = currentPermission
            _ = fusion.handle(.permissionChanged(granted: currentPermission))
        }
        _ = fusion.handle(.rimeAvailabilityChanged(installed: rimeManager.pluginInstalled))

        if started && tickTimer == nil {
            startTickTimer()
        }
        syncCollectionLifecycle()
        publish(fusion.snapshot(), force: true)
        onPanelTransition?(.open(level))
    }

    /// 在面板保持可见的前提下切换级别：不停止采集与 IPC，不清空输入历史。
    func switchPanel(to level: PanelLevel) {
        guard panelVisible else {
            showPanel(level)
            return
        }
        guard panelLevel != level else { return }
        panelLevel = level
        persistPanelState()
        onPanelTransition?(.switchLevel(level))
    }

    /// 统一关闭入口：同步关闸、停止普通按键监听与 Rime IPC、递增代际、清空历史与高亮、隐藏窗口；
    /// 两套全局面板快捷键继续保持注册。
    func closePanelAndStopCollection() {
        let wasVisible = panelVisible
        panelVisible = false
        persistPanelState()

        tickTimer?.invalidate()
        tickTimer = nil
        isCollecting = false
        keyMonitor.stop()
        stopIPC()
        tapError = nil
        publish(fusion.handle(.panelClosed), force: true)
        if wasVisible {
            onPanelTransition?(.close)
        }
    }

    func openSettingsFromPanel() {
        onOpenSettings?()
    }

    private func persistPanelState() {
        let visible = panelVisible
        let level = panelLevel
        guard settingsStore.settings.panelVisible != visible || settingsStore.settings.panelLevel != level else {
            return
        }
        settingsStore.update {
            $0.panelVisible = visible
            $0.panelLevel = level
        }
    }

    func togglePause() {
        if fusion.paused {
            resumeMonitoring()
        } else {
            pauseMonitoring()
        }
    }

    func pauseMonitoring() {
        guard !fusion.paused else { return }
        // 先更新状态机，再由生命周期收口统一真正停止监听与 IPC。
        publish(fusion.handle(.pause), force: true)
        syncCollectionLifecycle()
    }

    func resumeMonitoring() {
        guard fusion.paused else { return }
        publish(fusion.handle(.resume), force: true)
        if permissionGranted {
            syncCollectionLifecycle()
        } else {
            permission.request()
        }
    }

    func setHintMode(_ mode: HintMode) {
        settingsStore.update { $0.hintMode = mode }
    }

    func requestInputMonitoringPermission() {
        permission.request()
        permission.openSystemSettings()
        permission.startPolling()
        if permission.isGranted {
            handlePermission(granted: true)
        }
    }

    /// 监听创建失败后的手动重试入口，避免只能重启应用。
    func retryMonitoring() {
        guard permissionGranted else {
            requestInputMonitoringPermission()
            return
        }
        // 重建会真正停掉监听与 IPC：先复位采集闸门，否则健康运行时调用本入口，
        // 停掉监听后 isCollecting 仍为 true，syncCollectionLifecycle 会误判
        // 「已在采集」而不重建，采集静默死亡（假运行）。
        isCollecting = false
        // 重建前先停掉失效的旧监听与旧 IPC 代际，确保失效 tap 能真正重建，
        // 而不是在可能仍被系统持有的旧 tap 上空转。
        keyMonitor.stop()
        stopIPC()
        tapError = nil
        syncCollectionLifecycle()
    }

    func installRimePlugin() throws -> RimeInstallResult {
        let result = try rimeManager.install()
        _ = fusion.handle(.rimeAvailabilityChanged(installed: rimeManager.pluginInstalled))
        publish(fusion.snapshot(), force: true)
        return result
    }

    func uninstallRimePlugin() throws -> RimeInstallResult {
        let result = try rimeManager.uninstall()
        _ = fusion.handle(.rimeAvailabilityChanged(installed: rimeManager.pluginInstalled))
        publish(fusion.snapshot(), force: true)
        return result
    }

    func refreshRimeStatus() {
        publish(fusion.snapshot(), force: true)
    }

    func openRimeBackupsDirectory() {
        let directory = rimeManager.paths.backupsDirectory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        NSWorkspace.shared.open(directory)
    }

    func openRimeUserDirectory() {
        try? FileManager.default.createDirectory(at: rimeManager.paths.rimeUserDirectory, withIntermediateDirectories: true)
        NSWorkspace.shared.open(rimeManager.paths.rimeUserDirectory)
    }

    // MARK: - Callbacks

    private func configureCallbacks() {
        permission.onGrantedChange = { [weak self] granted in
            MainActor.assumeIsolated {
                self?.handlePermission(granted: granted)
            }
        }
        keyMonitor.onKeyEvent = { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, self.panelVisible, self.isCollecting else { return }
                let fusionEvent: FusionEvent = event.isDown ? .keyDown(event) : .keyUp(event)
                self.publish(self.fusion.handle(fusionEvent))
            }
        }
        keyMonitor.onMouseClick = { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.panelVisible, self.isCollecting else { return }
                self.publish(self.fusion.handle(.mouseClicked))
            }
        }
        frontmostMonitor.onChange = { [weak self] bundleID in
            MainActor.assumeIsolated {
                guard let self else { return }
                let snapshot = self.fusion.handle(.frontmostAppChanged(bundleID))
                self.publish(snapshot)
                self.syncCollectionLifecycle()
            }
        }
        inputSourceMonitor.onChange = { [weak self] kind in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.publish(self.fusion.handle(.inputSourceChanged(kind: kind)))
            }
        }
        hotkeyManager.onAction = { [weak self] action in
            MainActor.assumeIsolated {
                self?.handleHotkey(action)
            }
        }
        ipcService.onEvents = { [weak self] events, generation in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.handleRimeEvents(events, generation: generation)
                }
            }
        }
        ipcService.onError = { [weak self] error in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.ipcError = error.localizedDescription
                }
            }
        }
    }

    private func handleRimeEvents(_ events: [RimeWireEvent], generation: Int) {
        guard !events.isEmpty else { return }
        // 异步事件必须同时通过同步闸门、环境闸门与代际校验：
        // 暂停 / 黑名单 / 权限丢失期间到达的事件一律丢弃；上一代 IPC 的残留事件也不能穿透重启。
        guard panelVisible,
              isCollecting,
              !fusion.paused,
              !fusion.blacklisted,
              permissionGranted,
              generation == ipcService.activeGeneration else {
            return
        }
        var latest = fusion.snapshot()
        for event in events {
            latest = fusion.handle(.rime(event))
        }
        publish(latest, force: true)
    }

    // MARK: - Permission

    private func handlePermission(granted: Bool) {
        permissionGranted = granted
        if granted {
            _ = fusion.handle(.permissionChanged(granted: true))
            publish(fusion.snapshot(), force: true)
            syncCollectionLifecycle()
        } else {
            publish(fusion.handle(.permissionChanged(granted: false)), force: true)
            syncCollectionLifecycle()
        }
    }

    // MARK: - Monitoring lifecycle

    /// 采集生命周期统一收口。面板可见性、权限、暂停、黑名单任一条件变化后都从这里走：
    /// 仅当面板可见且满足全部条件时才真正启动按键监听与 IPC，任一条件不满足立即真正停采。
    private func syncCollectionLifecycle() {
        let shouldCollect = started && panelVisible && permissionGranted && !fusion.paused && !fusion.blacklisted
        if shouldCollect {
            guard !isCollecting else { return }
            startMonitoring()
        } else {
            stopCollection()
        }
    }

    /// 真正停止采集：同步关闸、停按键监听、停 IPC。
    private func stopCollection() {
        guard isCollecting else { return }
        isCollecting = false
        keyMonitor.stop()
        stopIPC()
    }

    private func startMonitoring() {
        guard permissionGranted, !fusion.paused, !fusion.blacklisted else { return }
        if !keyMonitor.isRunning {
            if !keyMonitor.start() {
                // tap 创建失败是监听故障，不是权限丢失：不伪造 permissionChanged(false)
                // 污染融合状态机（否则重试成功后面板仍停留在「缺少权限」）。
                // 停掉旧 IPC 代际避免残留读取，故障以 tapError 如实呈现。
                isCollecting = false
                stopIPC()
                tapError = "无法创建键盘监听，请检查「输入监控」权限。"
                publish(fusion.snapshot(), force: true)
                return
            }
        }
        tapError = nil
        isCollecting = true
        startIPC(restart: false)
    }

    private func startIPC(restart: Bool, attempt: Int = 0) {
        ipcGeneration += 1
        let generation = ipcGeneration
        let service = ipcService
        ipcQueue.async { [weak self] in
            guard let self else { return }
            do {
                if restart {
                    try service.restart()
                } else {
                    try service.start()
                }
                DispatchQueue.main.async {
                    guard generation == self.ipcGeneration else { return }
                    self.ipcError = nil
                    _ = self.fusion.handle(.rimeAvailabilityChanged(installed: self.rimeManager.pluginInstalled))
                    self.publish(self.fusion.snapshot(), force: true)
                }
            } catch {
                // 首次失败先短延迟重试一次；内存盘偶发 resource busy 不应让采集永久停摆。
                if attempt < 1 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                        guard let self, generation == self.ipcGeneration else { return }
                        self.startIPC(restart: restart, attempt: attempt + 1)
                    }
                    return
                }
                DispatchQueue.main.async {
                    guard generation == self.ipcGeneration else { return }
                    self.ipcError = error.localizedDescription
                    _ = self.fusion.handle(.rimeAvailabilityChanged(installed: self.rimeManager.pluginInstalled))
                    self.publish(self.fusion.snapshot(), force: true)
                }
            }
        }
    }

    private func stopIPC() {
        ipcGeneration += 1
        let service = ipcService
        ipcQueue.async {
            service.stop()
        }
    }

    // MARK: - Settings / lifecycle

    private func observeSettings() {
        settingsCancellable = settingsStore.$settings
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] settings in
                self?.applySettings(settings)
            }
    }

    /// 设置变化入口。Combine 订阅依赖 RunLoop，测试可直接调用本方法驱动。
    func applySettings(_ settings: AppSettings) {
        var configuration = FusionConfiguration(settings: settings)
        configuration.blacklist.insert(ownBundleID)
        fusion.applyConfiguration(configuration)
        registerHotkeys(settings)
        // 黑名单在这里变化时同样必须立即真正停采 / 恢复，而不是只改显示状态。
        syncCollectionLifecycle()
        publish(fusion.snapshot(), force: true)
    }

    /// 供测试等待 IPC 队列上的停止 / 重启动作落盘完成。
    func waitForIPCQueueForTesting() {
        ipcQueue.sync {}
    }

    /// 全局快捷键入口。暂停与两套面板开关各自独立分发，不共用一个无法区分动作的回调。
    func handleHotkey(_ action: HotkeyAction) {
        switch action {
        case .pause:
            togglePause()
        case .keymapPanel, .fullPanel:
            guard let level = action.panelLevel else { return }
            if let onTogglePanel {
                onTogglePanel(level)
            } else {
                togglePanel(level)
            }
        }
    }

    /// 供测试观察面板快捷键分发的钩子；未设置时直接走 `togglePanel(_:)`。
    var onTogglePanel: ((PanelLevel) -> Void)?
    var onPanelTransition: ((PanelTransition) -> Void)?
    var onOpenSettings: (() -> Void)?

    /// 三项快捷键各自独立注册。只有分配发生变化（或上次有未生效项需要重试）时才
    /// 重建注册，其余设置变化不触碰已注册的全局快捷键。
    private func registerHotkeys(_ settings: AppSettings) {
        let assignments = settings.hotkeyAssignments
        guard assignments != lastHotkeyAssignments || !hotkeyFailures.isEmpty else { return }
        lastHotkeyAssignments = assignments
        hotkeyFailures = hotkeyManager.register(assignments)
    }

    private func observeWake() {
        wakeObserver = wakeNotificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handleWake()
            }
        }
    }

    private func handleWake() {
        inputSourceMonitor.refresh()
        frontmostMonitor.refresh()
        publish(fusion.handle(.wake), force: true)
        // 唤醒同样遵守采集生命周期收口：任一条件不满足都必须真正停采（含 IPC），
        // 不能只关 isCollecting 闸门留下仍在运行的监听与内存盘。
        guard panelVisible, permissionGranted, !fusion.paused, !fusion.blacklisted else {
            stopCollection()
            return
        }
        // 条件满足：强制重建按键监听（系统可能在休眠中把 tap 停用），并重启 IPC
        // 以校验 / 恢复内存盘挂载。
        keyMonitor.stop()
        if !keyMonitor.start() {
            isCollecting = false
            stopIPC()
            tapError = "休眠唤醒后无法恢复键盘监听。"
            return
        }
        isCollecting = true
        startIPC(restart: true)
    }

    private func startTickTimer() {
        installTickTimer(interval: 1.0)
    }

    private func installTickTimer(interval: TimeInterval) {
        tickTimer?.invalidate()
        tickInterval = interval
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.started else { return }
                self.publish(self.fusion.handle(.tick(now: HeYingClock.now)))
            }
        }
        timer.tolerance = interval * 0.1
        RunLoop.main.add(timer, forMode: .common)
        tickTimer = timer
    }

    /// 只有余晖消退或卡顿倒计时需要 10Hz；完全空闲时降到 1Hz，空闲 CPU 趋近零。
    private func updateTickRate() {
        let needsFastTick = !snapshot.highlights.isEmpty
            || (fusion.configuration.hintMode == .stutter
                && snapshot.nextRole != nil
                && !snapshot.hintsVisible)
        let desired: TimeInterval = needsFastTick ? 0.1 : 1.0
        if desired != tickInterval {
            installTickTimer(interval: desired)
        }
    }

    private func publish(_ candidate: FusionSnapshot, force: Bool = false) {
        let fading = !candidate.highlights.isEmpty || !snapshot.highlights.isEmpty
        let changed = force
            || candidate.revision != snapshot.revision
            || candidate.state != snapshot.state
            || candidate.paragraphs != snapshot.paragraphs
            || candidate.hintsVisible != snapshot.hintsVisible
            || candidate.nextRole != snapshot.nextRole
            || candidate.rimeConnected != snapshot.rimeConnected
            || candidate.rimePluginInstalled != snapshot.rimePluginInstalled
            || candidate.asciiMode != snapshot.asciiMode
            || candidate.paused != snapshot.paused
            || candidate.missingPermission != snapshot.missingPermission
            || candidate.blacklisted != snapshot.blacklisted
            || candidate.frontmostBundleID != snapshot.frontmostBundleID
        if changed || fading {
            snapshot = candidate
        }
        let status = rimeManager.status(runtimeConnected: candidate.rimeConnected)
        if status != rimeStatus {
            rimeStatus = status
        }
        if tickTimer != nil {
            updateTickRate()
        }
    }
}
