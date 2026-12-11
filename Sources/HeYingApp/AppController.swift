import AppKit
import Combine
import HeYingCore

@MainActor
final class AppController: ObservableObject {
    let settingsStore: SettingsStore
    let rimeManager: RimePluginManager

    @Published private(set) var snapshot: FusionSnapshot
    @Published private(set) var rimeStatus: RimePluginStatus
    @Published private(set) var permissionGranted: Bool
    @Published private(set) var ipcError: String?
    @Published private(set) var hotkeyRegistrationFailed: Bool = false
    @Published private(set) var tapError: String?

    private(set) var fusion: InputFusion
    let ipcService: IPCService

    private let permission: InputMonitoringPermission
    private let keyMonitor: KeyEventMonitor
    private let frontmostMonitor: FrontmostAppMonitor
    private let inputSourceMonitor: InputSourceMonitor
    private let hotkeyManager: HotkeyManager
    private let ipcQueue = DispatchQueue(label: "com.honlnk.heying.ipc.lifecycle")
    private let ownBundleID: String

    private var tickTimer: Timer?
    private var tickInterval: TimeInterval = 1.0
    private var settingsCancellable: AnyCancellable?
    private var wakeObserver: NSObjectProtocol?
    private var ipcGeneration = 0
    private var started = false
    private var lastRegisteredHotkey: KeyCombo?
    private var hasRegisteredHotkey = false

    init(
        settingsStore: SettingsStore = SettingsStore(),
        ipcService: IPCService = IPCService(),
        rimeManager: RimePluginManager = .production()
    ) {
        let ownBundleID = Bundle.main.bundleIdentifier ?? "com.honlnk.heying"
        var configuration = FusionConfiguration(settings: settingsStore.settings)
        configuration.blacklist.insert(ownBundleID)
        let fusion = InputFusion(
            configuration: configuration,
            now: HeYingClock.now,
            inputSourceIsSquirrel: InputSourceMonitor.currentIsSquirrel(),
            missingPermission: !InputMonitoringPermission.current
        )

        self.settingsStore = settingsStore
        self.rimeManager = rimeManager
        self.ownBundleID = ownBundleID
        self.fusion = fusion
        self.snapshot = fusion.snapshot()
        self.rimeStatus = rimeManager.status(runtimeConnected: false)
        self.permissionGranted = InputMonitoringPermission.current
        self.permission = InputMonitoringPermission()
        self.keyMonitor = KeyEventMonitor()
        self.frontmostMonitor = FrontmostAppMonitor()
        self.inputSourceMonitor = InputSourceMonitor()
        self.hotkeyManager = HotkeyManager()
        self.ipcService = ipcService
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
        registerHotkey(settingsStore.settings.pauseHotkey)
        observeSettings()
        observeWake()
        startTickTimer()

        _ = fusion.handle(.rimeAvailabilityChanged(installed: rimeManager.pluginInstalled))
        if permissionGranted {
            _ = fusion.handle(.permissionChanged(granted: true))
            startMonitoring()
        } else {
            _ = fusion.handle(.permissionChanged(granted: false))
        }
        publish(fusion.snapshot(), force: true)
    }

    func stop() {
        guard started else { return }
        started = false
        tickTimer?.invalidate()
        tickTimer = nil
        settingsCancellable?.cancel()
        settingsCancellable = nil
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
        permission.stopPolling()
        keyMonitor.stop()
        frontmostMonitor.stop()
        inputSourceMonitor.stop()
        _ = hotkeyManager.register(nil)
        lastRegisteredHotkey = nil
        hasRegisteredHotkey = false
        ipcGeneration += 1
        ipcQueue.sync {
            self.ipcService.stop()
        }
        settingsStore.persist()
    }

    // MARK: - Actions

    func togglePause() {
        if fusion.paused {
            resumeMonitoring()
        } else {
            pauseMonitoring()
        }
    }

    func pauseMonitoring() {
        guard !fusion.paused else { return }
        keyMonitor.stop()
        stopIPC()
        publish(fusion.handle(.pause), force: true)
    }

    func resumeMonitoring() {
        guard fusion.paused else { return }
        publish(fusion.handle(.resume), force: true)
        if permissionGranted {
            startMonitoring()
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
                guard let self else { return }
                let fusionEvent: FusionEvent = event.isDown ? .keyDown(event) : .keyUp(event)
                self.publish(self.fusion.handle(fusionEvent))
            }
        }
        keyMonitor.onMouseClick = { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.publish(self.fusion.handle(.mouseClicked))
            }
        }
        frontmostMonitor.onChange = { [weak self] bundleID in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.publish(self.fusion.handle(.frontmostAppChanged(bundleID)))
            }
        }
        inputSourceMonitor.onChange = { [weak self] isSquirrel in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.publish(self.fusion.handle(.inputSourceChanged(isSquirrel: isSquirrel)))
            }
        }
        hotkeyManager.onTrigger = { [weak self] in
            MainActor.assumeIsolated {
                self?.togglePause()
            }
        }
        ipcService.onEvents = { [weak self] events in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.handleRimeEvents(events)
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

    private func handleRimeEvents(_ events: [RimeWireEvent]) {
        guard !events.isEmpty else { return }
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
            if !fusion.paused {
                startMonitoring()
            }
        } else {
            keyMonitor.stop()
            stopIPC()
            publish(fusion.handle(.permissionChanged(granted: false)), force: true)
        }
    }

    // MARK: - Monitoring lifecycle

    private func startMonitoring() {
        guard permissionGranted, !fusion.paused else { return }
        if !keyMonitor.isRunning {
            if !keyMonitor.start() {
                tapError = "无法创建键盘监听，请检查「输入监控」权限。"
                _ = fusion.handle(.permissionChanged(granted: false))
                publish(fusion.snapshot(), force: true)
                return
            }
        }
        tapError = nil
        startIPC(restart: false)
    }

    private func startIPC(restart: Bool) {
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

    private func applySettings(_ settings: AppSettings) {
        var configuration = FusionConfiguration(settings: settings)
        configuration.blacklist.insert(ownBundleID)
        fusion.applyConfiguration(configuration)
        registerHotkey(settings.pauseHotkey)
        publish(fusion.snapshot(), force: true)
    }

    private func registerHotkey(_ combo: KeyCombo?) {
        if hasRegisteredHotkey, combo == lastRegisteredHotkey, !hotkeyRegistrationFailed {
            return
        }
        lastRegisteredHotkey = combo
        hasRegisteredHotkey = true
        hotkeyRegistrationFailed = !hotkeyManager.register(combo)
    }

    private func observeWake() {
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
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
        guard permissionGranted, !fusion.paused else { return }
        keyMonitor.stop()
        if !keyMonitor.start() {
            tapError = "休眠唤醒后无法恢复键盘监听。"
            return
        }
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
