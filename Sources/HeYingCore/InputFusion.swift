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
    /// 当前输入源形态：只有鼠须管（双拼）会同步 Rime；全拼与英文只高亮按键。
    /// 展示层据此区分「全拼输入」与「英文输入」，行为上两者一致。
    public var inputSourceKind: InputSourceKind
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
    case inputSourceChanged(kind: InputSourceKind)
    case mouseClicked
    case permissionChanged(granted: Bool)
    case rimeAvailabilityChanged(installed: Bool)
    case pause
    case resume
    case panelClosed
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
    public private(set) var inputSourceKind: InputSourceKind
    public private(set) var missingPermission: Bool
    public private(set) var paused: Bool
    public private(set) var rimePluginInstalled: Bool
    public private(set) var rimeSessionActive: Bool
    public private(set) var rimeAsciiMode: Bool
    /// 非空 commit 之后、收到 Rime 清空组合的空 update 之前的组合生命周期闸门。
    public private(set) var awaitingPostCommitClear: Bool
    /// commit 闸门开启时刻；超过 `postCommitGateTimeout` 仍无空 update 即按已丢失处理。
    private var postCommitGateOpenedAt: TimeInterval?
    /// 部分上屏（commit 的编码是已观察完整组合编码的严格前缀）后正在等待剩余编码：
    /// 剩余编码与已上屏前缀同段续写，不得拆成两张卡片。
    public private(set) var partialCommitAwaitingRest: Bool
    /// 最近一次 commit 事件携带的按键代数（旧版插件为 nil）。
    private var commitEpoch: Int?
    /// commit 时预期随后出现的 auto-select 剩余编码（Speller set_input(rest) 的产物）。
    private var expectedRestAfterCommit: String
    /// commit 事件之后按下的、应产生回显的物理按键数（字母 / 退格）。
    private var keysTypedAfterCommit: Int
    /// 最近一次「完整组合编码」update（无已选前缀、无已消耗长度），用于推导预期剩余编码。
    private var lastFullCompositionCode: String
    /// 冷启动 / 环境复位后遇到进行中的旧组合：等待空组合边界再同步下一段。
    public private(set) var awaitingCompositionBoundary: Bool
    /// 边界等待期间记录的旧组合 commit 按键代数（nil = 尚未等到 commit 或旧版插件）。
    /// 高于该代数的事件证明旧组合已收尾且用户开始了新输入。
    private var boundaryWaitCommitEpoch: Int?
    /// 边界检查武装位：武装期间首个无法由已观察物理输入解释的组合事件进入边界等待。
    private var boundaryCheckArmed: Bool
    /// 本次武装以来观察到的物理字母按键数。旧组合编码的长度超过它能解释的范围
    /// 时（用户只按了一个新键不能证明完整旧组合都是新输入），进入边界等待。
    private var lettersObservedSinceArm: Int
    /// 最近一次「应产生 Rime 回显却还没等到」的中文按键计数（字母 / 退格）。
    public private(set) var keysAwaitingRimeEcho: Int
    /// 最早一个仍在等待 Rime 回显的按键时刻。
    private var firstAwaitingEchoAt: TimeInterval?

    private var now: TimeInterval
    private var lastRimeEventAt: TimeInterval?

    public init(
        configuration: FusionConfiguration = FusionConfiguration(),
        now: TimeInterval = HeYingClock.now,
        inputSourceKind: InputSourceKind = .doublePinyin,
        missingPermission: Bool = false
    ) {
        self.configuration = configuration
        self.session = InputSession(historyLimit: configuration.historyLimit)
        self.hint = HintEngine(mode: configuration.hintMode, threshold: configuration.stutterThreshold)
        self.highlights = KeyHighlightState()
        self.revision = 0
        self.frontmostBundleID = nil
        self.inputSourceKind = inputSourceKind
        self.missingPermission = missingPermission
        self.paused = false
        self.rimePluginInstalled = false
        self.rimeSessionActive = false
        self.rimeAsciiMode = false
        self.awaitingPostCommitClear = false
        self.postCommitGateOpenedAt = nil
        self.partialCommitAwaitingRest = false
        self.commitEpoch = nil
        self.expectedRestAfterCommit = ""
        self.keysTypedAfterCommit = 0
        self.lastFullCompositionCode = ""
        self.awaitingCompositionBoundary = false
        self.boundaryWaitCommitEpoch = nil
        // 冷启动：武装边界检查，首个无法由已观察物理输入解释的组合事件视为旧组合。
        self.boundaryCheckArmed = true
        self.lettersObservedSinceArm = 0
        self.keysAwaitingRimeEcho = 0
        self.firstAwaitingEchoAt = nil
        self.now = now
        self.lastRimeEventAt = nil
    }

    public var asciiMode: Bool {
        guard inputSourceKind == .doublePinyin else { return true }
        return rimeConnected ? rimeAsciiMode : false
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

    /// 有效连接状态。Rime 事件只可能来自鼠须管输入源，切到全拼 / 英文后
    /// 立即视为未连接（后续按键只高亮，不再按双拼还原，也不进入回显等待）；
    /// 纯空闲永远保持待命（不因固定时间无事件断开），失活由
    /// `refreshRimeLiveness()` 的短促回显超时主动触发。
    public var rimeConnected: Bool {
        guard inputSourceKind == .doublePinyin,
              rimePluginInstalled, rimeSessionActive, !paused, lastRimeEventAt != nil else {
            return false
        }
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
        // 与前台切换共用一套迁移逻辑：设置在不动前台应用的情况下改变黑名单归属时，
        // 同样要复位环境（丢弃旧组合、清闸门与回显计数、重新武装启动边界），
        // 不遗留旧组合编码、commit 闸门或回显计数。
        let wasBlacklisted = blacklisted
        self.configuration = configuration
        let nowBlacklisted = blacklisted
        session.setHistoryLimit(configuration.historyLimit)
        hint.updateConfiguration(mode: configuration.hintMode, threshold: configuration.stutterThreshold)
        highlights.prune(at: now, fadeDuration: configuration.keyFadeDuration)
        if frontmostBundleID != nil, nowBlacklisted != wasBlacklisted {
            runBlacklistTransition(entered: nowBlacklisted)
        }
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
            inputSourceKind: inputSourceKind,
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
        case .inputSourceChanged(let kind):
            handleInputSource(kind)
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
        case .panelClosed:
            handlePanelClosed()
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

        switch event.key {
        case .letter(let character):
            // 已观察的真实字母按键：边界检查用「编码能否被这些键完全解释」判定旧组合。
            lettersObservedSinceArm += 1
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
            let outcome = session.backspace()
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
                // Esc 在组合非空时必然触发 Rime 清空回显，计入待回显用于失活判定。
                if session.currentHasContent, !awaitingPostCommitClear {
                    keysAwaitingRimeEcho += 1
                    if firstAwaitingEchoAt == nil { firstAwaitingEchoAt = event.timestamp }
                }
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
                case .space, .enter:
                    // 空格 / 回车在组合非空时是选字或上屏操作：express_editor 下必然
                    // 产生 commit 回显，fluid_editor 下由 select 快照回显（插件订阅
                    // select_notifier）；计入待回声用于失活判定。
                    // 数字键可能只是翻页 / 选候选且不产生任何事件，方向键只移动光标，
                    // 均不计入，避免把正常操作误判成插件失活。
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
        // 早于待回显按键到达的事件（如代际更替的残留）不重置回显等待，
        // 否则失活判定会被陈旧事件永久掩盖。
        switch firstAwaitingEchoAt {
        case nil:
            keysAwaitingRimeEcho = 0
        case let awaiting? where event.receivedAt >= awaiting:
            keysAwaitingRimeEcho = 0
            firstAwaitingEchoAt = nil
        default:
            break
        }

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
            // 中英往返会重建组合（AsciiComposer 进入 ascii 时清空组合且不发
            // update_notifier）：旧闸门、边界等待与完整组合记忆的等待对象都已
            // 不存在，必须成对清除。只清代数锚、保留等待位会让边界等待退化成
            // 「无锚永久等待」，吞掉回中文后的第一段输入；陈旧的完整组合编码
            // 则会把新上屏误判成部分上屏。
            awaitingPostCommitClear = false
            postCommitGateOpenedAt = nil
            partialCommitAwaitingRest = false
            commitEpoch = nil
            expectedRestAfterCommit = ""
            keysTypedAfterCommit = 0
            awaitingCompositionBoundary = false
            boundaryWaitCommitEpoch = nil
            lastFullCompositionCode = ""
        }

        if asciiMode {
            return
        }

        // —— 启动边界等待（需求文档：鹤影启动前 Rime 已在输入中，等下一段再同步）——
        // 冷启动 / 环境复位武装后，首个「编码无法由已观察物理输入完全解释」的组合
        // 事件（非空 update / select / hello，或非空编码的 commit——含首条事件就是
        // 旧组合上屏的情况）属于鹤影错过开头的旧组合；进入等待后旧组合的全部事件
        // 都被抑制，直到空组合边界（空 update / 空 hello）、旧组合 commit 收尾
        // （无代数的旧版插件），或带代数时旧组合 commit 之后到达的空组合边界 /
        // 更高代数的新物理键事件（见下方等待分支）。
        // 用户只按一个新物理键不能证明完整旧组合都是新输入：已敲键数少于编码长度
        // 时仍然进入等待。等待期间物理按键只保留高亮。
        // 纯标点等无字母编码是原子事件（只有新按键才可能产生），不触发等待。
        // 此等待刻意不设超时：旧组合可以合法地长期挂着（用户翻候选页），
        // 「等下一段再同步」是需求文档的明确语义；失活判定不受影响——插件死掉时
        // 根本不会有事件到达本函数，回声超时照常触发。
        let isStaleCompositionCode = !codeIsExplainableByObservedInput(event.code)
        if boundaryCheckArmed, !awaitingCompositionBoundary, isStaleCompositionCode,
           (isCompositionSnapshot(event.kind) && !event.code.isEmpty)
               || (event.kind == .hello && !event.code.isEmpty)
               || (event.kind == .commit && !normalizeCode(event.code).isEmpty) {
            awaitingCompositionBoundary = true
            // 本地乐观编码属于被旧组合吞掉的按键（它们已进入旧组合的编码尾部），
            // 静默丢弃，不显示缺了开头或编码错位的残缺内容。
            session.discardCurrent()
            hint.setParagraphActive(false)
        }
        if awaitingCompositionBoundary {
            switch event.kind {
            case .update where event.code.isEmpty,
                 .select where event.code.isEmpty,
                 .hello where event.code.isEmpty:
                // 空组合边界到达；该事件本身继续按正常路径收尾。
                awaitingCompositionBoundary = false
                boundaryCheckArmed = false
                boundaryWaitCommitEpoch = nil
            case .commit:
                // 旧组合的上屏不同步显示（会缺开头按键）。librime 的 Commit()
                // 之后必然紧跟 Clear()：带按键代数时保持等待到空组合边界，期间
                // 同代事件（含冷启动部分上屏的剩余编码）继续被抑制；无代数
                // （旧版插件）无法区分剩余编码与新输入，按缺 Clear 语义立即
                // 恢复同步，避免丢失 Clear 时长时间抑制新输入。
                if event.keyEpoch != nil {
                    boundaryWaitCommitEpoch = event.keyEpoch
                } else {
                    awaitingCompositionBoundary = false
                    boundaryCheckArmed = false
                    boundaryWaitCommitEpoch = nil
                }
                revision += 1
                return
            default:
                if let epoch = event.keyEpoch,
                   let committedEpoch = boundaryWaitCommitEpoch,
                   epoch > committedEpoch {
                    // 高于旧 commit 代数的事件来自新物理键：旧组合已收尾，
                    // 恢复同步，本事件按正常路径处理。
                    awaitingCompositionBoundary = false
                    boundaryCheckArmed = false
                    boundaryWaitCommitEpoch = nil
                } else {
                    revision += 1
                    return
                }
            }
        }

        // 走到这里的事件没有被判定为旧组合（可由已观察输入解释或是原子事件）：
        // 同步已与真实输入对齐，解除武装，后续事件不再做边界检查。
        // option（中英开关等）不携带组合状态，不能证明同步已对齐，不解除武装；
        // 否则唤醒后先按 caps lock 会让遗留旧组合绕过边界检查直接显示。
        if boundaryCheckArmed, event.kind != .option {
            boundaryCheckArmed = false
        }

        if event.kind == .hello, awaitingPostCommitClear {
            // 新插件代际意味着旧组合已被引擎丢弃：清空闸门并归档已确认内容。
            awaitingPostCommitClear = false
            postCommitGateOpenedAt = nil
            partialCommitAwaitingRest = false
            commitEpoch = nil
            archiveCurrentAfterCommitGate()
        }

        if awaitingPostCommitClear {
            if isCompositionSnapshot(event.kind) {
                if event.code.isEmpty {
                    // Clear（或取消）到达。部分上屏时剩余编码可能还在同一物理键
                    // 事件内合成（librime Speller：Commit → Clear → set_input(rest)），
                    // 闸门保持开启等它到达；新物理键的清空（epoch 递增）说明用户
                    // 取消了剩余编码，收尾归档。旧版插件无 epoch，无法证明同键，
                    // 保守收尾。
                    if partialCommitAwaitingRest {
                        let isNewPhysicalKey: Bool
                        if let epoch = event.keyEpoch, let commitEpoch {
                            isNewPhysicalKey = epoch > commitEpoch
                        } else {
                            // 无按键代数（旧版插件）证明不了取消：与「缺 Clear」语义
                            // 一致地继续等待剩余编码，由预期剩余匹配、新组合事件或
                            // 闸门超时兜底收尾。
                            isNewPhysicalKey = false
                        }
                        if isNewPhysicalKey {
                            closePostCommitGate()
                            archiveCurrentAfterCommitGate()
                            revision += 1
                            return
                        }
                        revision += 1
                        return
                    }
                    // 完整上屏的 Clear：解除闸门，空 update 在下方照常归档整段。
                    closePostCommitGate()
                } else {
                    // commit 之后的非空组合事件：部分上屏时同一物理键合成的剩余
                    // 编码（epoch 相同）或与预期剩余一致的编码与已上屏前缀同段续写；
                    // 其余按新组合处理（先归档旧段），无证据的按陈旧回声在窗口内
                    // 抑制，窗口到期即恢复，不永久丢弃。
                    let normalized = normalizeCode(event.code)
                    let matchesExpectedRest =
                        !expectedRestAfterCommit.isEmpty && normalized == expectedRestAfterCommit
                    let sameKeyEvent = event.keyEpoch != nil && event.keyEpoch == commitEpoch
                    if partialCommitAwaitingRest {
                        if sameKeyEvent || matchesExpectedRest {
                            // 剩余编码到达：与已上屏前缀同段续写，不归档。它同时是新的
                            // 组合起点——之后的 commit 只携带这段剩余编码——完整组合
                            // 记忆随之改写成它，否则剩余编码的上屏会再被判成一次
                            // 部分上屏（select 快照先到时不经过下方对它的刷新）。
                            closePostCommitGate()
                            lastFullCompositionCode = normalized
                        } else {
                            // 剩余编码丢失（如 FindEarlierMatch 路径）：先归档旧段。
                            closePostCommitGate()
                            archiveCurrentAfterCommitGate()
                        }
                    } else {
                        let looksLikeNewComposition =
                            keysTypedAfterCommit > 0
                            || !event.selectedText.isEmpty
                            || matchesExpectedRest
                        if looksLikeNewComposition {
                            closePostCommitGate()
                            archiveCurrentAfterCommitGate()
                        } else {
                            revision += 1
                            return
                        }
                    }
                }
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
        case .update, .select:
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

    /// 组合状态快照事件（update / select 快照）在融合层的处理方式一致。
    private func isCompositionSnapshot(_ kind: RimeWireEventKind) -> Bool {
        kind == .update || kind == .select
    }

    /// 编码能否由已观察物理输入完全解释。纯标点等无字母编码是原子事件；
    /// 字母编码只有在已观察字母数覆盖其长度时才认定为新输入的回显——
    /// 用户只按一个新物理键不能证明完整旧组合都是新输入。
    private func codeIsExplainableByObservedInput(_ code: String) -> Bool {
        let normalized = normalizeCode(code)
        guard !normalized.isEmpty else { return true }
        return lettersObservedSinceArm > 0 && normalized.count <= lettersObservedSinceArm
    }

    /// 关闭 commit 生命周期闸门并清理其全部派生状态。
    private mutating func closePostCommitGate() {
        awaitingPostCommitClear = false
        postCommitGateOpenedAt = nil
        partialCommitAwaitingRest = false
        commitEpoch = nil
        expectedRestAfterCommit = ""
        keysTypedAfterCommit = 0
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
        // librime：组合段无候选时 ConfirmCurrentSelection 走「确认原始输入」，
        // 快照 selectedText 为空但消耗长度非空。被确认的前缀将原样上屏，
        // 以按键原文呈现为文字块，不能让它既无文字又无编码地从面板消失。
        let selectedText = event.selectedText.isEmpty ? selectedKeys : event.selectedText
        session.applyRimeComposition(
            selectedKeys: selectedKeys,
            selectedText: selectedText,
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
            closePostCommitGate()
            archiveCurrentAfterCommitGate()
        }

        if event.text.isEmpty && event.code.isEmpty {
            session.setPendingKeys("")
            hint.setParagraphActive(hasUncommittedComposition)
            return
        }

        // librime 核实过的语义：Context::Commit() 先触发 commit_notifier 再 Clear()，
        // commit 事件携带此刻的 context.input 与本次上屏的全部文字。同一组合内已选而
        // 未上屏的前缀（select 快照的临时块）包含在其中，由 commitRime 整体替换；
        // 已经上屏过的文字不会再出现在之后的 commit 里。组合中未上屏的剩余部分也
        // 不会滞留在 commit 事件里——若存在，会以紧随其后的 update 事件报告。
        let code = normalizeCode(event.code)
        // auto-select 部分上屏（Speller::AutoSelectPreviousMatch / FindEarlierMatch 的
        // _auto_commit 路径：set_input(converted) → Commit() → Clear() → set_input(rest)）
        // 会在 commit 之后把剩余编码重新写回组合。commit 的编码是已观察完整组合编码的
        // 严格前缀时即为部分上屏：剩余编码到达后与已上屏前缀同段续写，不拆卡片。
        // 注意 FindEarlierMatch 路径的成功试探会以 kGuess 形态覆盖
        // lastFullCompositionCode（试探码 == commit code），该路径推导恒为空——
        // 剩余编码按完整上屏处理（Clear 归档），属已知限制。
        if !code.isEmpty, lastFullCompositionCode.hasPrefix(code) {
            expectedRestAfterCommit = String(lastFullCompositionCode.dropFirst(code.count))
        } else {
            expectedRestAfterCommit = ""
        }
        session.commitRime(text: event.text, code: code)
        awaitingPostCommitClear = true
        postCommitGateOpenedAt = max(now, event.receivedAt)
        partialCommitAwaitingRest = !expectedRestAfterCommit.isEmpty
        commitEpoch = event.keyEpoch
        keysTypedAfterCommit = 0

        if code.isEmpty {
            // 标点等无编码上屏：组合已结束，立即收尾（随后的空 update 不会再有内容）。
            session.endParagraph()
            hint.setParagraphActive(false)
        } else {
            // 等待 commit 后的空 update 到达；部分上屏则继续等同一段内的剩余编码。
            hint.setParagraphActive(hasUncommittedComposition)
        }
    }

    /// 提示引擎的「段落活动」只看是否存在未提交的组合：剩余编码非空，
    /// 或当前段还挂着临时显示的候选（provisional 块）。已锁定上屏的
    /// 文字不算活动组合。
    private var hasUncommittedComposition: Bool {
        !session.pendingKeys.isEmpty || session.current.pieces.contains(where: \.isProvisional)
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
        closePostCommitGate()
        awaitingCompositionBoundary = false
        boundaryWaitCommitEpoch = nil
        // 失活前的完整组合记忆属于已丢失的旧会话：重连后的上屏若与它前缀匹配，
        // 会被误判成部分上屏（预期剩余编码永远等不到）。
        lastFullCompositionCode = ""
        // 失活后的重连属于「短暂重连」：首条有效 update 可立即显示，
        // 不回到无条件吞首条事件的旧行为。
        boundaryCheckArmed = false
        hint.setParagraphActive(hasUncommittedComposition)
        revision += 1
    }

    /// 恢复策略：commit 后的空 Clear update 正常在毫秒级到达；超过窗口仍未到达
    /// 即判定该 update 已丢失（例如心跳过期恰好落在两次追加之间）。此时归档
    /// 已确认内容并恢复即时显示。后续 Rime 事件照常处理，只是不再被闸门压住。
    /// 部分上屏等待剩余编码同样以此窗口兜底：剩余编码丢失时归档已确认内容。
    private mutating func expirePostCommitGateIfOverdue() {
        guard awaitingPostCommitClear, let openedAt = postCommitGateOpenedAt else { return }
        guard now - openedAt > Self.postCommitGateTimeout else { return }
        closePostCommitGate()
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

        if nowBlacklisted != wasBlacklisted {
            runBlacklistTransition(entered: nowBlacklisted)
        }
        revision += 1
    }

    /// 黑名单归属变化（前台切换或设置动态修改）共用的环境复位：
    /// 进入时丢弃旧组合、清闸门与回显计数、按新代际武装边界检查；
    /// 退出时无条件重新武装，保证切回后旧组合仍等待空组合边界。
    private mutating func runBlacklistTransition(entered: Bool) {
        if entered {
            closePostCommitGate()
            awaitingCompositionBoundary = false
            boundaryWaitCommitEpoch = nil
            // 黑名单期间键盘与 IPC 全部停止：黑名单前记录的完整组合编码属于
            // 已丢失的会话，不得参与重连后的部分上屏推导。
            lastFullCompositionCode = ""
            // 进入黑名单期间 IPC 停止、事件被插件跳过：退出后按新代际做边界检查。
            boundaryCheckArmed = true
            lettersObservedSinceArm = 0
            session.discardCurrent()
        } else {
            closePostCommitGate()
            lastFullCompositionCode = ""
            session.discardCurrent()
            hint.setParagraphActive(false)
            lettersObservedSinceArm = 0
            // 退出黑名单时无条件重新武装边界检查：黑名单期间发生的暂停恢复或
            // 失活判定会清掉进入时设置的武装位，这里与进入分支对称地恢复，
            // 保证切回后无法解释的旧组合 update 仍等待空组合边界。
            boundaryCheckArmed = true
        }
    }

    private mutating func handleInputSource(_ kind: InputSourceKind) {
        let previousAscii = asciiMode
        inputSourceKind = kind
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

    private mutating func handlePanelClosed() {
        session.clearAll()
        hint.setParagraphActive(false)
        highlights.clear()
        resetRimeSessionState(kind: .environmentReset)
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
        closePostCommitGate()
        awaitingCompositionBoundary = false
        boundaryWaitCommitEpoch = nil
        keysAwaitingRimeEcho = 0
        firstAwaitingEchoAt = nil
        lastRimeEventAt = nil
        lastFullCompositionCode = ""
        lettersObservedSinceArm = 0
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
