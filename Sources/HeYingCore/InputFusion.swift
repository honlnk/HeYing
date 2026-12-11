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

    private var now: TimeInterval
    private var lastRimeEventAt: TimeInterval?
    private var lastCommitCode: String?
    private var lastCommitAt: TimeInterval?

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
        self.now = now
        self.lastRimeEventAt = nil
        self.lastCommitCode = nil
        self.lastCommitAt = nil
    }

    public var asciiMode: Bool {
        rimeSessionActive ? rimeAsciiMode : !inputSourceIsSquirrel
    }

    public var blacklisted: Bool {
        guard let frontmostBundleID else { return false }
        return configuration.blacklist.contains(frontmostBundleID)
    }

    /// 超过该时长没有任何 Rime 事件，视为插件失活；避免插件崩溃后仍显示「已连接」。
    public static let rimeLivenessTimeout: TimeInterval = 60

    public var rimeConnected: Bool {
        guard rimePluginInstalled, rimeSessionActive, !paused else { return false }
        guard let lastRimeEventAt else { return false }
        return now - lastRimeEventAt <= Self.rimeLivenessTimeout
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
            let outcome = session.backspace(rimeConnected: rimeSessionActive)
            guard outcome != .none else { return }
            hint.registerBackspace(pendingKeyCount: session.pendingKeyCount, at: event.timestamp)
            if !session.currentHasContent {
                hint.setParagraphActive(false)
            }
            revision += 1

        case .escape:
            if rimeSessionActive {
                // Rime 仍是权威；先乐观清空，随后以 update 事件为准。
                session.setPendingKeys("")
                hint.setParagraphActive(session.currentHasContent)
            } else {
                session.cancelParagraph()
                hint.setParagraphActive(false)
            }
            revision += 1

        case .space, .enter, .digit, .up, .down, .left, .right:
            guard !rimeSessionActive else { return }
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
        let wasActive = rimeSessionActive
        let previousAscii = asciiMode

        if !rimePluginInstalled {
            rimePluginInstalled = true
        }

        let gap = lastRimeEventAt.map { event.receivedAt - $0 } ?? .infinity
        let isFreshConnection = !wasActive || (event.kind == .hello && gap > 30)

        // 启动半截防护：刚连接时 Rime 已处于输入中途，跳过这段残缺输入。
        if isFreshConnection,
           (event.kind == .update || event.kind == .hello),
           !event.code.isEmpty,
           event.code.count > 1 {
            rimeSessionActive = true
            rimeAsciiMode = event.asciiMode
            suppressRime = true
            session.discardCurrent()
            hint.setParagraphActive(false)
            lastRimeEventAt = event.receivedAt
            revision += 1
            return
        }

        rimeSessionActive = true
        rimeAsciiMode = event.asciiMode
        lastRimeEventAt = event.receivedAt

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
        }

        if asciiMode {
            return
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

        // 提交事件之后偶尔会有同一编码的陈旧 update 到达，直接忽略，避免重影。
        if event.kind == .update,
           let lastCommitCode,
           let lastCommitAt,
           event.receivedAt - lastCommitAt < 0.3,
           event.code == lastCommitCode,
           event.selectedText.isEmpty {
            revision += 1
            return
        }

        switch event.kind {
        case .hello:
            applyRimeUpdate(event)
            revision += 1
        case .update:
            applyRimeUpdate(event)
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

    private mutating func applyRimeCommit(_ event: RimeWireEvent) {
        if event.text.isEmpty && event.code.isEmpty {
            session.setPendingKeys("")
            hint.setParagraphActive(session.currentHasContent)
            return
        }

        let code = normalizeCode(event.code)
        let provisional = session.current.pieces.filter(\.isProvisional)
        var committedKeys = code
        var remaining = ""

        if let exact = provisional.last(where: {
            !$0.keys.isEmpty && !event.text.isEmpty && $0.text == event.text
        }) {
            // 上屏文字正是之前已选的候选：沿用它的编码前缀，剩余编码按 Rime 的
            // 上报口径推导，避免把整串编码都算进已上屏部分。
            committedKeys = exact.keys
            if code.hasPrefix(exact.keys) {
                remaining = String(code.dropFirst(exact.keys.count))
            } else if !code.isEmpty {
                // commit 事件直接携带的就是剩余编码。
                remaining = code
            }
        } else if !code.isEmpty, !event.text.isEmpty {
            let units = Flypy.decode(code: code)
            let occupiesWholeCode = units.reduce(0) { $0 + $1.code.count } == code.count
            if occupiesWholeCode,
               units.allSatisfy(\.isComplete),
               units.count > 1,
               event.text.count > 0,
               event.text.count < units.count {
                // 只上屏了前几个音节：锁定对应编码，剩余部分继续留在当前段。
                let prefixKeys = units.prefix(event.text.count).map(\.code).joined()
                if code.hasPrefix(prefixKeys) {
                    committedKeys = prefixKeys
                    remaining = String(code.dropFirst(prefixKeys.count))
                }
            }
        }

        session.commitRime(text: event.text, code: committedKeys)
        if !remaining.isEmpty {
            session.setPendingKeys(remaining)
        }
        suppressRime = false
        lastCommitCode = event.code
        lastCommitAt = event.receivedAt

        if event.code.isEmpty {
            // 标点或没有任何剩余编码的直接上屏：Rime 不会再有组合更新，立即收尾。
            session.endParagraph()
            hint.setParagraphActive(false)
        } else {
            // 非空编码可能只是部分上屏：先保留当前段，等后续 update 报告剩余编码，
            // 或在 update 清空组合时由 applyRimeUpdate 统一归档。
            hint.setParagraphActive(session.currentHasContent)
        }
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
            session.discardCurrent()
        } else if wasBlacklisted && !nowBlacklisted {
            suppressRime = false
            session.discardCurrent()
            hint.setParagraphActive(false)
        }
        revision += 1
    }

    private mutating func handleInputSource(isSquirrel: Bool) {
        let previousAscii = asciiMode
        inputSourceIsSquirrel = isSquirrel
        guard !rimeSessionActive else {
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
        guard !rimeSessionActive else { return }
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
            rimeSessionActive = false
            suppressRime = false
        } else {
            missingPermission = false
            session.discardCurrent()
            hint.setParagraphActive(false)
            highlights.clear()
            rimeSessionActive = false
            suppressRime = false
        }
        revision += 1
    }

    private mutating func handleRimeAvailability(installed: Bool) {
        rimePluginInstalled = installed
        if !installed {
            rimeSessionActive = false
            suppressRime = false
            lastRimeEventAt = nil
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
        rimeSessionActive = false
        suppressRime = false
        lastRimeEventAt = nil
        revision += 1
    }

    private mutating func resume() {
        guard paused else { return }
        paused = false
        session.discardCurrent()
        hint.setParagraphActive(false)
        highlights.clear()
        rimeSessionActive = false
        suppressRime = false
        lastRimeEventAt = nil
        revision += 1
    }

    private mutating func handleWake() {
        guard !paused else { return }
        if session.currentHasContent {
            session.endParagraph()
        }
        hint.setParagraphActive(false)
        highlights.clear()
        rimeSessionActive = false
        suppressRime = false
        lastRimeEventAt = nil
        revision += 1
    }

    private mutating func lastNow(_ value: TimeInterval) {
        if value > now { now = value }
    }

    private func normalizeCode(_ code: String) -> String {
        code.lowercased().filter { $0.isASCII && $0.isLetter }
    }
}
