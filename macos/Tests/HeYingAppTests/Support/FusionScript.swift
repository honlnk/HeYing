import Foundation
import HeYingCore

/// 用真实的融合状态机「排练」一段输入，得到与运行时同源的快照。
/// 只走公开的 `handle(_:)` 入口，不手工拼装快照字段。
struct FusionScript {
    private(set) var fusion: InputFusion
    private var clock: TimeInterval = 10
    /// 当前组合已输入的编码，用于生成 Rime 回显。
    private var typed = ""
    /// 鼠须管当前是否处于英文模式。插件发来的每个事件都带着这个标志，这里同样如此：
    /// 切到英文后，后续回显不会再把状态翻回中文。
    private var asciiMode = false

    init(
        hintMode: HintMode = .persistent,
        stutterThreshold: TimeInterval = 1.5,
        keyFadeDuration: TimeInterval = 0.5,
        historyLimit: Int = 5,
        inputSourceKind: InputSourceKind = .doublePinyin
    ) {
        fusion = InputFusion(
            configuration: FusionConfiguration(
                hintMode: hintMode,
                stutterThreshold: stutterThreshold,
                historyLimit: historyLimit,
                keyFadeDuration: keyFadeDuration
            ),
            now: 0,
            inputSourceKind: inputSourceKind
        )
    }

    var snapshot: FusionSnapshot { fusion.snapshot() }

    /// 已连接 Rime：安装插件并收到鼠须管的 hello。
    mutating func connectRime() {
        installPlugin()
        rimeEvent(.hello)
    }

    mutating func installPlugin() {
        _ = fusion.handle(.rimeAvailabilityChanged(installed: true))
    }

    private mutating func advanceClock(_ seconds: TimeInterval) -> TimeInterval {
        clock += seconds
        return clock
    }

    private mutating func key(_ key: PhysicalKey) {
        let down = advanceClock(0.08)
        _ = fusion.handle(.keyDown(PhysicalKeyEvent(
            key: key,
            isDown: true,
            isRepeat: false,
            commandLike: false,
            timestamp: down
        )))
        let up = down + 0.04
        _ = fusion.handle(.keyUp(PhysicalKeyEvent(
            key: key,
            isDown: false,
            isRepeat: false,
            commandLike: false,
            timestamp: up
        )))
        clock = up
    }

    private mutating func rimeEvent(
        _ kind: RimeWireEventKind,
        code: String = "",
        text: String = "",
        selected: String = "",
        consumed: Int = 0
    ) {
        let stamp = advanceClock(0.02)
        _ = fusion.handle(.rime(RimeWireEvent(
            kind: kind,
            timestamp: stamp,
            code: code,
            asciiMode: asciiMode,
            text: text,
            selectedText: selected,
            consumedCodeLength: consumed,
            receivedAt: stamp
        )))
    }

    /// 逐键输入一串字母；已连接时每个字母后跟一次 Rime 组合回显。
    mutating func type(_ code: String) {
        for character in code {
            key(.letter(character))
            typed.append(character)
            if fusion.rimeConnected {
                rimeEvent(.update, code: typed)
            }
        }
    }

    /// 按一个非字母键（空格、回车等）。
    mutating func press(_ key: PhysicalKey) {
        self.key(key)
    }

    /// 按一次退格。
    mutating func backspace() {
        key(.backspace)
        if !typed.isEmpty { typed.removeLast() }
        if fusion.rimeConnected {
            rimeEvent(.update, code: typed)
        }
    }

    /// 当前组合整体上屏，随后收到清空组合的回显。
    mutating func commit(_ text: String) {
        rimeEvent(.commit, code: typed, text: text)
        rimeEvent(.update)
        typed = ""
    }

    /// 不经过字母键的直接上屏（如中文标点）。
    mutating func commitDirect(_ text: String) {
        rimeEvent(.commit, text: text)
        rimeEvent(.update)
    }

    /// 时间流逝：驱动卡顿提示的超时与按键余晖。
    mutating func advance(_ seconds: TimeInterval) {
        clock += seconds
        _ = fusion.handle(.tick(now: clock))
    }

    mutating func setAsciiMode(_ enabled: Bool) {
        asciiMode = enabled
        rimeEvent(.option)
    }

    mutating func setInputSource(_ kind: InputSourceKind) {
        _ = fusion.handle(.inputSourceChanged(kind: kind))
    }

    mutating func pause() {
        _ = fusion.handle(.pause)
    }

    mutating func setPermission(_ granted: Bool) {
        _ = fusion.handle(.permissionChanged(granted: granted))
    }

    mutating func setFrontmost(_ bundleID: String?) {
        _ = fusion.handle(.frontmostAppChanged(bundleID))
    }
}
