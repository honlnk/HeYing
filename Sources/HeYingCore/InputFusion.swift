import Foundation

public struct FusionConfiguration: Equatable, Sendable {
    public var hintMode: HintMode
    public var stutterThreshold: TimeInterval
    public var historyLimit: Int
    public var keyFadeDuration: TimeInterval
    public var blacklist: Set<String>

    public init(
        hintMode: HintMode = .persistent,
        stutterThreshold: TimeInterval = 1.5,
        historyLimit: Int = 5,
        keyFadeDuration: TimeInterval = 0.5,
        blacklist: Set<String> = Set(BlacklistDefaults.bundleIDs)
    ) {
        self.hintMode = hintMode
        self.stutterThreshold = stutterThreshold
        self.historyLimit = historyLimit
        self.keyFadeDuration = keyFadeDuration
        self.blacklist = blacklist
    }

    public init(settings: AppSettings) {
        self.init(
            hintMode: settings.hintMode,
            stutterThreshold: settings.stutterThreshold,
            historyLimit: settings.historyLimit,
            keyFadeDuration: settings.keyFadeDuration,
            blacklist: Set(settings.blacklist)
        )
    }
}

public enum PanelState: String, Equatable, Sendable {
    case normal
    case english
    case paused
    case missingPermission
    case rimeDisconnected
    case blacklisted
}

public struct FusionSnapshot: Equatable, Sendable {
    public var state: PanelState
    public var paragraphs: [InputParagraph]
    public var currentParagraphID: Int?
    public var hintMode: HintMode
    public var hintsVisible: Bool
    public var nextRole: FlypyKeyRole?
    public var rimeConnected: Bool
    public var rimePluginInstalled: Bool
    public var asciiMode: Bool
    public var paused: Bool
    public var missingPermission: Bool
    public var blacklisted: Bool
    public var frontmostBundleID: String?
    public var highlights: KeyHighlightState
    public var now: TimeInterval
    public var revision: Int

    public var currentParagraph: InputParagraph? {
        guard let currentParagraphID else { return nil }
        return paragraphs.first { $0.id == currentParagraphID }
    }
}

public enum FusionEvent: Equatable, Sendable {
    case keyDown(PhysicalKeyEvent)
    case keyUp(PhysicalKeyEvent)
    case rime(RimeWireEvent)
    case frontmostAppChanged(String?)
    case inputSourceChanged(isSquirrel: Bool)
    case mouseClicked
    case permissionChanged(granted: Bool)
    case rimeAvailabilityChanged(installed: Bool)
    case pause
    case resume
    case wake
    case tick(now: TimeInterval)
}

/// 双数据源融合器：按键监听负责高亮、卡顿计时与本地乐观编码；
/// Rime 插件负责中英文状态、编码校正与上屏文字。
public struct InputFusion: Sendable {
    public private(set) var configuration: FusionConfiguration
    public private(set) var session: InputSession
    public private(set) var hint: HintEngine
    public private(set) var highlights: KeyHighlightState
    public private(set) var revision: Int
    public private(set) var frontmostBundleID: String?
    public private(set) var inputSourceIsSquirrel: Bool
    public private(set) var missingPermission: Bool
    public private(set) var paused: Bool
    public private(set) var rimePluginInstalled: Bool
    public private(set) var rimeSessionActive: Bool
    public private(set) var rimeAsciiMode: Bool
    public private(set) var suppressRime: Bool
    /// 非空 commit 之后、收到 Rime 清空组合的空 update 之前的组合生命周期闸门。
    public private(set) var awaitingPostCommitClear: Bool
    /// commit 闸门开启时刻；超过 `postCommitGateTimeout` 仍无空 update 即按已丢失处理。
    private var postCommitGateOpenedAt: TimeInterval?
    /// commit 时预期随后出现的 auto-select 剩余编码（Speller set_input(rest) 的产物）。
    private var expectedRestAfterCommit: String
    /// commit 事件之后按下的、应产生回显的物理按键数（字母 / 退格）。
    private var keysTypedAfterCommit: Int
    /// 最近一次「完整组合编码」update（无已选前缀、无已消耗长度），用于推导预期剩余编码。
    private var lastFullCompositionCode: String
    /// 冷启动 / 环境复位后遇到进行中的旧组合：等待空组合边界再同步下一段。
    public private(set) var awaitingCompositionBoundary: Bool
    /// 边界检查武装位：武装期间首个无物理输入对应的非空 update 进入边界等待。
    private var boundaryCheckArmed: Bool
    /// 本次会话启动以来是否出现过物理输入（按键 / 鼠标）。
    private var sawPhysicalInputSinceSessionStart: Bool
    /// 最近一次「应产生 Rime 回显却还没等到」的中文按键计数（字母 / 退格）。
    public private(set) var keysAwaitingRimeEcho: Int
    /// 最早一个仍在等待 Rime 回显的按键时刻。
    private var firstAwaitingEchoAt: TimeInterval?

    private var now: TimeInterval
    private var lastRimeEventAt: TimeInterval?

    public init(
        configuration: FusionConfiguration = FusionConfiguration(),
        now: TimeInterval = HeYingClock.now,
        inputSourceIsSquirrel: Bool = true,
        missingPermission: Bool = false
    ) {
        self.configuration = configuration
        self.session = InputSession(historyLimit: configuration.historyLimit)
        self.hint = HintEngine(mode: configuration.hintMode, threshold: configuration.stutterThreshold)
        self.highlights = KeyHighlightState()
        self.revision = 0
        self.frontmostBundleID = nil
        self.inputSourceIsSquirrel = inputSourceIsSquirrel
        self.missingPermission = missingPermission
        self.paused = false
        self.rimePluginInstalled = false
        self.rimeSessionActive = false
        self.rimeAsciiMode = false
        self.suppressRime = false
        self.awaitingPostCommitClear = false
        self.postCommitGateOpenedAt = nil
        self.expectedRestAfterCommit = ""
        self.keysTypedAfterCommit = 0
        self.lastFullCompositionCode = ""
        self.awaitingCompositionBoundary = false
        // 冷启动：武装边界检查，首个无物理输入对应的非空 update 视为进行中的旧组合。
        self.boundaryCheckArmed = true
        self.sawPhysicalInputSinceSessionStart = false
        self.keysAwaitingRimeEcho = 0
        self.firstAwaitingEchoAt = nil
        self.now = now
        self.lastRimeEventAt = nil
    }

    public var asciiMode: Bool {
        rimeConnected ? rimeAsciiMode : !inputSourceIsSquirrel
    }

    public var blacklisted: Bool {
        guard let frontmostBundleID else { return false }
        return configuration.blacklist.contains(frontmostBundleID)
    }

    /// commit 后空 Clear update 的最大等待窗口。正常情况下该 update 在毫秒级到达；
    /// 超窗仍未到达即判定已丢失，归档已确认内容并恢复即时显示（可解释的恢复策略，
    /// 不靠永久丢弃事件掩盖）。
    public static let postCommitGateTimeout: TimeInterval = 2.0

    /// 应产生回显的按键发出后，等待 Rime 回显的短促超时。插件存活时回显在毫秒级到达；
    /// 超时即可判定插件失活，从待回显按键起计时，不机械等待固定空闲时长。
    public static let rimeEchoTimeout: TimeInterval = 2.0

    /// 有效连接状态。纯空闲永远保持待命（不因固定时间无事件断开）；
    /// 失活由 `refreshRimeLiveness()` 的短促回显超时主动触发。
    public var rimeConnected: Bool {
        guard rimePluginInstalled, rimeSessionActive, !paused, lastRimeEventAt != nil else { return false }
        return true
    }

    public var state: PanelState {
        if paused { return .paused }
        if blacklisted { return .blacklisted }
        if missingPermission { return .missingPermission }
        if asciiMode { return .english }
        if !rimeConnected { return .rimeDisconnected }
        return .normal
    }

    public mutating func applySettings(_ settings: AppSettings) {
        configuration = FusionConfiguration(settings: settings)
        session.setHistoryLimit(settings.historyLimit)
        hint.updateConfiguration(mode: settings.hintMode, threshold: settings.stutterThreshold)
        highlights.prune(at: now, fadeDuration: settings.keyFadeDuration)
        revision += 1
    }

    public mutating func applyConfiguration(_ configuration: FusionConfiguration) {
        self.configuration = configuration
        session.setHistoryLimit(configuration.historyLimit)
        hint.updateConfiguration(mode: configuration.hintMode, threshold: configuration.stutterThreshold)
        highlights.prune(at: now, fadeDuration: configuration.keyFadeDuration)
        revision += 1
    }

    public func snapshot() -> FusionSnapshot {
        let blockHints = state == .paused || state == .blacklisted || state == .missingPermission || state == .english
        let currentID = session.currentHasContent ? session.current.id : nil
        return FusionSnapshot(
            state: state,
            paragraphs: session.displayedParagraphs,
            currentParagraphID: currentID,
            hintMode: configuration.hintMode,
            hintsVisible: blockHints ? false : hint.isVisible,
            nextRole: (state == .normal || state == .rimeDisconnected)
                ? (session.currentHasContent ? hint.nextRole : .initial)
                : nil,
            rimeConnected: rimeConnected,
            rimePluginInstalled: rimePluginInstalled,
            asciiMode: asciiMode,
            paused: paused,
            missingPermission: missingPermission,
            blacklisted: blacklisted,
            frontmostBundleID: frontmostBundleID,
            highlights: highlights,
            now: now,
            revision: revision
        )
    }

    @discardableResult
    public mutating func handle(_ event: FusionEvent) -> FusionSnapshot {
        switch event {
        case .keyDown(let keyEvent):
            lastNow(keyEvent.timestamp)
            refreshRimeLiveness()
            handleKeyDown(keyEvent)
        case .keyUp(let keyEvent):
            lastNow(keyEvent.timestamp)
            if let id = keyEvent.key.highlightID {
                highlights.keyUp(id, at: keyEvent.timestamp)
            }
        case .rime(let rimeEvent):
            handleRimeEvent(rimeEvent)
        case .frontmostAppChanged(let bundleID):
            handleFrontmostApp(bundleID)
        case .inputSourceChanged(let isSquirrel):
            handleInputSource(isSquirrel: isSquirrel)
        case .mouseClicked:
            handleMouseClick()
        case .permissionChanged(let granted):
            handlePermission(granted: granted)
        case .rimeAvailabilityChanged(let installed):
            handleRimeAvailability(installed: installed)
        case .pause:
            pause()
        case .resume:
            resume()
        case .wake:
            handleWake()
        case .tick(let time):
            lastNow(time)
            refreshRimeLiveness()
            expirePostCommitGateIfOverdue()
            hint.tick(now: time)
            highlights.prune(at: time, fadeDuration: configuration.keyFadeDuration)
        }
        return snapshot()
    }

    // MARK: - Keyboard

    private mutating func handleKeyDown(_ event: PhysicalKeyEvent) {
        guard !paused, !blacklisted, !missingPermission else { return }
        if let id = event.key.highlightID {
            highlights.keyDown(id, at: event.timestamp)
        }
        if event.isRepeat {
            // 长按退格需要连续回退；其他按键的重复只保留高亮，不做二次编码。
            if case .backspace = event.key {
                // continue
            } else {
                return
            }
        }
        if case .modifier = event.key {
            return
        }
        if event.commandLike {
            return
        }
        if asciiMode {
            return
        }

        // 会话内出现过真实物理输入：其后的 Rime 非空 update 不再视为旧组合回声。
        sawPhysicalInputSinceSessionStart = true

        switch event.key {
        case .letter(let character):
            if rimeConnected {
                // 连接状态下字母必然触发 Rime update 回显；记入待回声计数用于失活判定。
                keysAwaitingRimeEcho += 1
                if firstAwaitingEchoAt == nil { firstAwaitingEchoAt = event.timestamp }
            }
            if awaitingPostCommitClear {
                keysTypedAfterCommit += 1
            }
            if awaitingCompositionBoundary {
                // 旧组合边界等待期间抑制本地乐观编码（避免显示缺了前缀的残缺内容），
                // 高亮与提示不受影响。
                break
            }
            session.appendLetter(character)
            let count = session.pendingKeyCount
            hint.registerKey(pendingKeyCount: count, at: event.timestamp)
            if count > 0, count % 2 == 0, let unit = session.current.pendingUnits.last {
                if unit.isComplete {
                    hint.registerValidPair(at: event.timestamp)
                } else if unit.isInvalid {
                    hint.registerIllegalPair(at: event.timestamp)
                }
            }
            revision += 1

        case .backspace:
            if rimeConnected, session.currentHasContent, !awaitingPostCommitClear {
                // 只有组合确实有内容时退格才会让 Rime 更新组合；空组合退格不产生
                // 回显，不计入待回声计数（避免空闲后误判失活）。
                keysAwaitingRimeEcho += 1
                if firstAwaitingEchoAt == nil { firstAwaitingEchoAt = event.timestamp }
            }
            if awaitingCompositionBoundary {
                break
            }
            let outcome = session.backspace(rimeConnected: rimeConnected)
            // 闸门开启期间退格在 Rime 侧（组合已清空）与本地都不会有任何效果：
            // 不计入 commit 后按键数，避免让紧随的陈旧回声被误判为新组合回显。
            if outcome != .none, awaitingPostCommitClear {
                keysTypedAfterCommit += 1
            }
            guard outcome != .none else { return }
            hint.registerBackspace(pendingKeyCount: session.pendingKeyCount, at: event.timestamp)
            if !session.currentHasContent {
                hint.setParagraphActive(false)
            }
            revision += 1

        case .escape:
            if rimeConnected {
                // Rime 仍是权威；先乐观清空，随后以 update 事件为准。
                session.setPendingKeys("")
                hint.setParagraphActive(session.currentHasContent)
            } else {
                session.cancelParagraph()
                hint.setParagraphActive(false)
            }
            revision += 1

        case .space, .enter, .digit, .up, .down, .left, .right:
            if rimeConnected, session.currentHasContent, !awaitingPostCommitClear {
                switch event.key {
                case .space, .enter, .digit:
                    // 空格 / 回车 / 数字在组合非空时是选字或上屏操作，Rime 必然
                    // 产生 commit / update 回显；计入待回声用于失活判定，
                    // 避免插件失活后按空格面板无反馈也永不降级。
                    // 方向键只移动光标 / 翻页，可能不触发 update，不计入。
                    keysAwaitingRimeEcho += 1
                    if firstAwaitingEchoAt == nil { firstAwaitingEchoAt = event.timestamp }
                default:
                    break
                }
            }
            guard !rimeConnected else { return }
            if session.currentHasContent {
                session.endParagraph()
                hint.setParagraphActive(false)
                revision += 1
            }

        case .tab, .deleteForward, .punctuation, .capsLock, .function, .other, .modifier:
            break
        }
    }

    // MARK: - Rime

    private mutating func handleRimeEvent(_ event: RimeWireEvent) {
        lastNow(max(now, event.receivedAt))
        let previousAscii = asciiMode

        if !rimePluginInstalled {
            rimePluginInstalled = true
        }

        rimeSessionActive = true
        rimeAsciiMode = event.asciiMode
        lastRimeEventAt = event.receivedAt
        keysAwaitingRimeEcho = 0
        firstAwaitingEchoAt = nil

        if paused || blacklisted || missingPermission {
            return
        }

        if asciiMode != previousAscii {
            if asciiMode {
                session.cancelParagraph()
            } else {
                session.discardCurrent()
            }
            hint.setParagraphActive(false)
            suppressRime = false
            // 中英往返会重建组合：旧闸门的等待对象已不存在，一并清除，
            // 避免回到中文后的首条 update 被陈旧闸门短暂压住。
            awaitingPostCommitClear = false
            postCommitGateOpenedAt = nil
            expectedRestAfterCommit = ""
            keysTypedAfterCommit = 0
        }

        if asciiMode {
            return
        }

        // —— 启动边界等待（需求文档：鹤影启动前 Rime 已在输入中，等下一段再同步）——
        // 冷启动 / 环境复位武装后，首个无物理输入对应的非空 update（或携带进行中
        // 组合的 hello）只能来自 HeYing 错过开头的旧组合；进入等待后旧组合的全部
        // 事件都被抑制，直到空组合边界（空 update / 空 hello）或旧组合 commit 收尾。
        // 等待期间物理按键不再解除武装——用户可能只是在向旧组合里继续输入。
        // 此等待刻意不设超时：旧组合可以合法地长期挂着（用户翻候选页），
        // 「等下一段再同步」是需求文档的明确语义；失活判定不受影响——插件死掉时
        // 根本不会有事件到达本函数，回声超时照常触发。
        if boundaryCheckArmed, !awaitingCompositionBoundary,
           !sawPhysicalInputSinceSessionStart,
           (event.kind == .update && !event.code.isEmpty)
               || (event.kind == .hello && !event.code.isEmpty) {
            awaitingCompositionBoundary = true
        }
        if awaitingCompositionBoundary {
            switch event.kind {
            case .update where event.code.isEmpty, .hello where event.code.isEmpty:
                // 空组合边界到达；该事件本身继续按正常路径收尾。
                awaitingCompositionBoundary = false
                boundaryCheckArmed = false
            case .commit:
                // 旧组合的上屏不同步显示（会缺开头按键）；其 Clear 即边界。
                awaitingCompositionBoundary = false
                boundaryCheckArmed = false
                revision += 1
                return
            default:
                revision += 1
                return
            }
        }

        if suppressRime {
            if event.kind == .commit {
                suppressRime = false
                session.discardCurrent()
                hint.setParagraphActive(false)
            } else if event.kind == .update || event.kind == .hello {
                if event.code.isEmpty {
                    suppressRime = false
                    session.discardCurrent()
                    hint.setParagraphActive(false)
                }
            }
            revision += 1
            return
        }

        if event.kind == .hello, awaitingPostCommitClear {
            // 新插件代际意味着旧组合已被引擎丢弃：清空闸门并归档已确认内容。
            awaitingPostCommitClear = false
            postCommitGateOpenedAt = nil
            archiveCurrentAfterCommitGate()
        }

        if awaitingPostCommitClear {
            if event.kind == .update, !event.code.isEmpty {
                // commit_notifier 之后 librime 立即 Clear() 并发出空 update（已按
                // librime 源码核实）。IPC 读取器保证按序交付，因此 commit 之后的
                // 非空 update 只有三种可能：commit 后新敲按键的回显、auto-select
                // 剩余编码（set_input(rest)）、或新组合的候选更新——全部立即恢复
                // 显示。只有「无物理输入、无已选前缀、编码又不匹配预期剩余」的
                // 事件按陈旧回声在窗口内抑制；窗口到期即恢复，不永久丢弃。
                //
                // 预期剩余推导（Speller::AutoSelectPreviousMatch，_auto_commit 路径）：
                // commit code 是旧组合全码、lastFullCompositionCode 是含新键的全码，
                // 两者之差即真实 rest。注意 FindEarlierMatch 路径的成功试探会以
                // kGuess 形态覆盖 lastFullCompositionCode（试探码 == commit code），
                // 该路径推导恒为空——剩余编码退回按键判据或窗口到期恢复，属已知限制。
                let looksLikeNewComposition =
                    keysTypedAfterCommit > 0
                    || !event.selectedText.isEmpty
                    || (!expectedRestAfterCommit.isEmpty
                        && normalizeCode(event.code) == expectedRestAfterCommit)
                if looksLikeNewComposition {
                    awaitingPostCommitClear = false
                    postCommitGateOpenedAt = nil
                    archiveCurrentAfterCommitGate()
                } else {
                    revision += 1
                    return
                }
            } else if event.kind == .update {
                awaitingPostCommitClear = false
                postCommitGateOpenedAt = nil
            }
        }

        switch event.kind {
        case .hello:
            applyRimeUpdate(event)
            if event.code.isEmpty {
                // 部署时组合为空：后续 update 都是全新输入，无需再做边界检查。
                boundaryCheckArmed = false
            }
            revision += 1
        case .update:
            applyRimeUpdate(event)
            if !event.code.isEmpty, event.selectedText.isEmpty, event.consumedCodeLength == 0 {
                lastFullCompositionCode = normalizeCode(event.code)
            }
            revision += 1
        case .option:
            revision += 1
        case .commit:
            applyRimeCommit(event)
            revision += 1
        }
    }

    private mutating func applyRimeUpdate(_ event: RimeWireEvent) {
        let code = event.code
        if code.isEmpty {
            // 已经出现过的真实上屏（含标点）在这里收尾：Rime 清空组合即表示一段输入结束。
            let hadCommittedPiece = session.current.pieces.contains {
                $0.origin == .rimeCommit || $0.origin == .punctuation
            }
            session.applyRimeComposition(selectedKeys: "", selectedText: "", remainingCode: "")
            if hadCommittedPiece && session.currentHasContent {
                session.endParagraph()
            }
            hint.syncPendingKeyCount(0)
            hint.setParagraphActive(session.currentHasContent)
            return
        }

        let consumed = min(max(0, event.consumedCodeLength), code.count)
        let selectedKeys = String(code.prefix(consumed))
        let remaining = String(code.dropFirst(consumed))
        session.applyRimeComposition(
            selectedKeys: event.selectedText.isEmpty ? "" : selectedKeys,
            selectedText: event.selectedText,
            remainingCode: remaining
        )
        hint.syncPendingKeyCount(remaining.count)
        hint.setParagraphActive(session.currentHasContent)

        // 提示计时只由物理按键推进；Rime 的回显更新不能重置卡顿计时，否则永远等不到提示。
        if remaining.count > 0,
           remaining.count % 2 == 0,
           let unit = session.current.pendingUnits.last,
           unit.isInvalid {
            hint.registerIllegalPair(at: event.receivedAt)
        }
    }

    /// 组合闸门开启期间归档当前段：commitRime 已把 pendingKeys 清空，此后本地乐观
    /// 追加的编码属于新组合、且会被权威 update 整体覆盖，归档只保留已确认的上屏
    /// 内容，避免把新组合的编码错并进已上屏的卡片。
    private mutating func archiveCurrentAfterCommitGate() {
        guard session.currentHasContent else { return }
        session.setPendingKeys("")
        session.endParagraph()
    }

    private mutating func applyRimeCommit(_ event: RimeWireEvent) {
        if awaitingPostCommitClear {
            // 上一组合的清空 update 丢失了；commit 的到来本身就证明组合已经重启，
            // 先归档旧段再处理，避免把新组合无限并入同一张卡片。
            awaitingPostCommitClear = false
            postCommitGateOpenedAt = nil
            archiveCurrentAfterCommitGate()
        }

        if event.text.isEmpty && event.code.isEmpty {
            session.setPendingKeys("")
            hint.setParagraphActive(session.currentHasContent)
            return
        }

        // librime 核实过的语义：Context::Commit() 先触发 commit_notifier 再 Clear()。
        // 因此 commit 事件携带的 code 是本次上屏全部文字对应的原始编码（含此前已选
        // 前缀的按键），text 是全部上屏文字；组合中未上屏的剩余部分绝不会滞留在
        // commit 事件里——若存在，会以紧随其后的 update 事件报告。
        let code = normalizeCode(event.code)
        // auto-select 部分上屏（Speller::AutoSelectPreviousMatch / FindEarlierMatch 的
        // _auto_commit 路径：set_input(converted) → Commit() → set_input(rest)）会在
        // commit 之后把剩余编码重新写回组合。若其空 Clear update 丢失，紧随的剩余
        // 编码 update 可据此立即识别为新组合，而不是被闸门压到下一次 commit。
        if !code.isEmpty, lastFullCompositionCode.hasPrefix(code) {
            expectedRestAfterCommit = String(lastFullCompositionCode.dropFirst(code.count))
        } else {
            expectedRestAfterCommit = ""
        }
        session.commitRime(text: event.text, code: code)
        suppressRime = false
        awaitingPostCommitClear = true
        postCommitGateOpenedAt = max(now, event.receivedAt)
        keysTypedAfterCommit = 0

        if code.isEmpty {
            // 标点等无编码上屏：组合已结束，立即收尾（随后的空 update 不会再有内容）。
            session.endParagraph()
            hint.setParagraphActive(false)
        } else {
            // 等待 commit 后的空 update 到达，由 applyRimeUpdate 统一归档整段。
            hint.setParagraphActive(session.currentHasContent)
        }
    }

    // MARK: - Liveness

    /// 失活判定：纯空闲永远保持待命（不因固定时间无事件显示断开）；
    /// 只有「确实应产生回显的按键」（字母，或组合非空时的退格）在短促超时内
    /// 没有任何 Rime 事件到达，才判定插件失活。计时起点是待回显按键本身，
    /// 不机械等待固定空闲时长。
    private mutating func refreshRimeLiveness() {
        guard rimeSessionActive, !paused, lastRimeEventAt != nil else { return }
        guard keysAwaitingRimeEcho > 0, let firstAwaiting = firstAwaitingEchoAt else { return }
        guard now - firstAwaiting >= Self.rimeEchoTimeout else { return }
        deactivateRimeSession()
    }

    /// 插件失活：断开会话状态，恢复输入源判断与本地段落规则；保留本地乐观编码。
    private mutating func deactivateRimeSession() {
        rimeSessionActive = false
        lastRimeEventAt = nil
        keysAwaitingRimeEcho = 0
        firstAwaitingEchoAt = nil
        awaitingPostCommitClear = false
        postCommitGateOpenedAt = nil
        expectedRestAfterCommit = ""
        keysTypedAfterCommit = 0
        awaitingCompositionBoundary = false
        // 失活后的重连属于「短暂重连」：首条有效 update 可立即显示，
        // 不回到无条件吞首条事件的旧行为。
        boundaryCheckArmed = false
        sawPhysicalInputSinceSessionStart = false
        suppressRime = false
        hint.setParagraphActive(session.currentHasContent)
        revision += 1
    }

    /// 恢复策略：commit 后的空 Clear update 正常在毫秒级到达；超过窗口仍未到达
    /// 即判定该 update 已丢失（例如心跳过期恰好落在两次追加之间）。此时归档
    /// 已确认内容并恢复即时显示。后续 Rime 事件照常处理，只是不再被闸门压住。
    private mutating func expirePostCommitGateIfOverdue() {
        guard awaitingPostCommitClear, let openedAt = postCommitGateOpenedAt else { return }
        guard now - openedAt > Self.postCommitGateTimeout else { return }
        awaitingPostCommitClear = false
        postCommitGateOpenedAt = nil
        archiveCurrentAfterCommitGate()
        revision += 1
    }

    // MARK: - Environment

    private mutating func handleFrontmostApp(_ bundleID: String?) {
        let wasBlacklisted = blacklisted
        frontmostBundleID = bundleID
        let nowBlacklisted = blacklisted

        if session.currentHasContent {
            session.endParagraph()
        }
        hint.setParagraphActive(false)
        highlights.clear()

        if nowBlacklisted && !wasBlacklisted {
            suppressRime = true
            awaitingPostCommitClear = false
            postCommitGateOpenedAt = nil
            expectedRestAfterCommit = ""
            keysTypedAfterCommit = 0
            awaitingCompositionBoundary = false
            // 进入黑名单期间 IPC 停止、事件被插件跳过：退出后按新代际做边界检查。
            boundaryCheckArmed = true
            sawPhysicalInputSinceSessionStart = false
            session.discardCurrent()
        } else if wasBlacklisted && !nowBlacklisted {
            suppressRime = false
            awaitingPostCommitClear = false
            session.discardCurrent()
            hint.setParagraphActive(false)
            // 退出黑名单时无条件重新武装边界检查：黑名单期间发生的暂停恢复或
            // 失活判定会清掉进入时设置的武装位，这里与进入分支对称地恢复，
            // 保证切回后首条无物理输入的旧组合 update 仍等待空组合边界。
            boundaryCheckArmed = true
        }
        revision += 1
    }

    private mutating func handleInputSource(isSquirrel: Bool) {
        let previousAscii = asciiMode
        inputSourceIsSquirrel = isSquirrel
        guard !rimeConnected else {
            revision += 1
            return
        }
        let newAscii = asciiMode
        if newAscii != previousAscii {
            if newAscii {
                session.cancelParagraph()
            } else {
                session.discardCurrent()
            }
            hint.setParagraphActive(false)
            highlights.clear()
        }
        revision += 1
    }

    private mutating func handleMouseClick() {
        guard !paused, !blacklisted, !missingPermission else { return }
        // 鼠标点击也是真实输入（如点选候选），其后到达的 update 不算旧组合回声。
        sawPhysicalInputSinceSessionStart = true
        guard !rimeConnected else { return }
        if session.currentHasContent {
            session.endParagraph()
            hint.setParagraphActive(false)
            revision += 1
        }
    }

    private mutating func handlePermission(granted: Bool) {
        if !granted {
            missingPermission = true
            session.discardCurrent()
            hint.setParagraphActive(false)
            highlights.clear()
            resetRimeSessionState(kind: .environmentReset)
        } else {
            missingPermission = false
            session.discardCurrent()
            hint.setParagraphActive(false)
            highlights.clear()
            resetRimeSessionState(kind: .environmentReset)
        }
        revision += 1
    }

    private mutating func handleRimeAvailability(installed: Bool) {
        rimePluginInstalled = installed
        if !installed {
            resetRimeSessionState(kind: .environmentReset)
            session.discardCurrent()
            hint.setParagraphActive(false)
        }
        revision += 1
    }

    private mutating func pause() {
        guard !paused else { return }
        paused = true
        session.clearAll()
        hint.setParagraphActive(false)
        highlights.clear()
        resetRimeSessionState(kind: .environmentReset)
        revision += 1
    }

    private mutating func resume() {
        guard paused else { return }
        paused = false
        session.discardCurrent()
        hint.setParagraphActive(false)
        highlights.clear()
        // 用户主动恢复：首条有效 update 立即显示，不吞首条事件。
        resetRimeSessionState(kind: .userResume)
        revision += 1
    }

    private mutating func handleWake() {
        guard !paused else { return }
        if session.currentHasContent {
            session.endParagraph()
        }
        hint.setParagraphActive(false)
        highlights.clear()
        resetRimeSessionState(kind: .environmentReset)
        revision += 1
    }

    /// 会话重启来源。`environmentReset`（首次启动、唤醒、黑名单恢复、权限恢复、
    /// 插件可用性变化）之后 Rime 可能处于一段 HeYing 从未见过的组合中：
    /// 遇到无物理输入对应的非空 update 时等待空组合边界再同步。
    /// `userResume`（暂停恢复）之后首条有效 update 立即显示。
    private enum SessionRestartKind {
        case environmentReset
        case userResume
    }

    /// 断开 Rime 会话时清空全部会话级闸门，避免陈旧状态跨会话泄漏。
    private mutating func resetRimeSessionState(kind: SessionRestartKind) {
        rimeSessionActive = false
        suppressRime = false
        awaitingPostCommitClear = false
        postCommitGateOpenedAt = nil
        expectedRestAfterCommit = ""
        keysTypedAfterCommit = 0
        awaitingCompositionBoundary = false
        keysAwaitingRimeEcho = 0
        firstAwaitingEchoAt = nil
        lastRimeEventAt = nil
        lastFullCompositionCode = ""
        sawPhysicalInputSinceSessionStart = false
        switch kind {
        case .environmentReset:
            boundaryCheckArmed = true
        case .userResume:
            boundaryCheckArmed = false
        }
    }

    private mutating func lastNow(_ value: TimeInterval) {
        if value > now { now = value }
    }

    private func normalizeCode(_ code: String) -> String {
        code.lowercased().filter { $0.isASCII && $0.isLetter }
    }
}
