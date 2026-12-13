import CryptoKit
import Darwin
import Foundation

public struct RimePaths: Equatable, Sendable {
    public var homeDirectory: URL
    public var rimeUserDirectory: URL
    public var appSupportDirectory: URL
    public var systemSquirrelPath: URL
    public var userSquirrelPath: URL

    public init(
        homeDirectory: URL,
        rimeUserDirectory: URL? = nil,
        appSupportDirectory: URL? = nil,
        systemSquirrelPath: URL = URL(fileURLWithPath: "/Library/Input Methods/Squirrel.app"),
        userSquirrelPath: URL? = nil
    ) {
        self.homeDirectory = homeDirectory
        self.rimeUserDirectory = rimeUserDirectory
            ?? homeDirectory.appendingPathComponent("Library/Rime", isDirectory: true)
        self.appSupportDirectory = appSupportDirectory
            ?? homeDirectory.appendingPathComponent("Library/Application Support/HeYing", isDirectory: true)
        self.systemSquirrelPath = systemSquirrelPath
        self.userSquirrelPath = userSquirrelPath
            ?? homeDirectory.appendingPathComponent("Library/Input Methods/Squirrel.app", isDirectory: true)
    }

    public static var production: RimePaths {
        RimePaths(homeDirectory: URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true))
    }

    /// 实际存在的鼠须管应用包，系统级在前。brew 默认装在 /Library，也可能只装在
    /// 用户目录下；两处各有一份时无法从外部得知运行的是哪一个，两份配置都要读。
    public var installedSquirrelPaths: [URL] {
        [systemSquirrelPath, userSquirrelPath].filter {
            FileManager.default.fileExists(atPath: $0.path)
        }
    }

    public var squirrelInstalled: Bool {
        !installedSquirrelPaths.isEmpty
    }

    public var pluginFileURL: URL {
        rimeUserDirectory.appendingPathComponent("lua/heying_notifier.lua")
    }

    public var backupsDirectory: URL {
        appSupportDirectory.appendingPathComponent("rime-backups", isDirectory: true)
    }
}

public enum RimePluginStatus: String, Equatable, Sendable {
    case squirrelNotInstalled
    case pluginNotInstalled
    case installedNotConnected
    case installNeedsRepair
    case connected

    public var displayName: String {
        switch self {
        case .squirrelNotInstalled: return "未安装鼠须管"
        case .pluginNotInstalled: return "插件未安装"
        case .installedNotConnected: return "已安装，待连接"
        case .installNeedsRepair: return "安装已失效，需重新安装"
        case .connected: return "已连接"
        }
    }
}

public struct RimeBackupManifest: Codable, Equatable, Sendable {
    public struct FileEntry: Codable, Equatable, Sendable {
        public var originalPath: String
        public var existed: Bool
        public var sha256: String?
        public var backupPath: String?

        public init(originalPath: String, existed: Bool, sha256: String?, backupPath: String?) {
            self.originalPath = originalPath
            self.existed = existed
            self.sha256 = sha256
            self.backupPath = backupPath
        }
    }

    public var createdAt: String
    public var files: [FileEntry]

    public init(createdAt: String, files: [FileEntry]) {
        self.createdAt = createdAt
        self.files = files
    }
}

public struct RimeInstalledManifest: Codable, Equatable, Sendable {
    /// 一个仍由鹤影维护注入的配置目标。
    public struct ConfigurationTarget: Codable, Equatable, Sendable {
        public var schemaID: String
        public var path: String
        public var sha256: String
        public var existedBefore: Bool

        public init(schemaID: String, path: String, sha256: String, existedBefore: Bool) {
            self.schemaID = schemaID
            self.path = path
            self.sha256 = sha256
            self.existedBefore = existedBefore
        }
    }

    public var schemaID: String
    public var installedAt: String
    public var pluginPath: String
    public var pluginSHA256: String
    public var configurationPath: String
    public var configurationSHA256: String
    public var configurationExistedBefore: Bool
    /// 所有仍由鹤影维护注入的配置目标（v2 字段）。旧格式清单没有该字段，
    /// 解码后为 nil，此时以 configurationPath 为唯一已知目标，绝不猜测其他路径。
    public var configurationTargets: [ConfigurationTarget]?

    public init(
        schemaID: String,
        installedAt: String,
        pluginPath: String,
        pluginSHA256: String,
        configurationPath: String,
        configurationSHA256: String,
        configurationExistedBefore: Bool,
        configurationTargets: [ConfigurationTarget]? = nil
    ) {
        self.schemaID = schemaID
        self.installedAt = installedAt
        self.pluginPath = pluginPath
        self.pluginSHA256 = pluginSHA256
        self.configurationPath = configurationPath
        self.configurationSHA256 = configurationSHA256
        self.configurationExistedBefore = configurationExistedBefore
        self.configurationTargets = configurationTargets
    }

    /// 全部已知注入目标。兼容旧格式：没有 v2 字段时退回单一 configurationPath。
    public var allConfigurationTargets: [ConfigurationTarget] {
        if let configurationTargets, !configurationTargets.isEmpty {
            return configurationTargets
        }
        return [ConfigurationTarget(
            schemaID: schemaID,
            path: configurationPath,
            sha256: configurationSHA256,
            existedBefore: configurationExistedBefore
        )]
    }
}

public struct RimeInstallResult: Equatable, Sendable {
    public var pluginPath: URL
    public var configurationPath: URL
    public var backupDirectory: URL
    public var changedFiles: [String]
    public var schemaID: String
    public var alreadyInstalled: Bool
    public var needsRedeploy: Bool
}

public enum RimePluginError: LocalizedError, Equatable {
    case squirrelNotInstalled
    case pluginSourceMissing(String)
    case unsupportedInlinePatch(String)
    case configurationUnreadable(String)
    case backupFailed(String)
    case installedFileModified(String)
    case manifestFailed(String)
    case pluginWriteFailed(String)
    case rollbackFailed(String)
    case schemaUndetermined([String])
    case unsupportedPathState(String, String)
    /// 目标路径上已有同名插件文件，但没有能证明它属于鹤影的安装清单。
    case pluginOwnershipUnproven(String)
    /// 按 librime 语义算出的当前启动方案不是双拼方案。
    case schemaNotDoublePinyin(String)
    /// 无法可靠确认当前启用的方案，拒绝按猜测的路径写入。
    case schemaUnverifiable(String)

    public var errorDescription: String? {
        switch self {
        case .squirrelNotInstalled:
            return "未检测到鼠须管，请先安装鼠须管"
        case .pluginSourceMissing(let path):
            return "找不到随应用打包的 Rime 插件：\(path)"
        case .unsupportedInlinePatch(let path):
            return "\(path) 使用了行内 patch 写法，鹤影无法安全增量注入；请改为块状 patch 后重试"
        case .configurationUnreadable(let message):
            return "无法安全读取 Rime 配置：\(message)"
        case .backupFailed(let message):
            return "备份 Rime 配置失败：\(message)"
        case .installedFileModified(let path):
            return "\(path) 在安装后被修改过，鹤影不会自动覆盖或删除它；请确认后手动处理"
        case .manifestFailed(let message):
            return "安装清单读写失败：\(message)"
        case .pluginWriteFailed(let message):
            return "Rime 插件文件操作失败：\(message)"
        case .rollbackFailed(let message):
            return "安装失败且自动恢复原配置也失败：\(message)；请从鹤影备份目录手动检查"
        case .schemaUndetermined(let candidates):
            let names = candidates.joined(separator: "、")
            return "无法确定当前启用的双拼方案（候选：\(names)）。请先在鼠须管中切换到要接入的双拼方案再安装，或只保留一个双拼方案"
        case .unsupportedPathState(let path, let kind):
            return "路径 \(path) 的类型是\(kind)，鹤影拒绝自动处理；请手动检查该路径后重试"
        case .pluginOwnershipUnproven(let path):
            return "\(path)：找不到能证明该文件属于鹤影的安装清单（install-manifest.json）。"
                + "鹤影不会覆盖、接管或删除它，也不会按猜测的路径改动任何配置。"
                + "请先手动确认并处理（移走或删除该文件，或恢复安装清单）后重试"
        case .schemaNotDoublePinyin(let schemaID):
            return "当前启用的方案是 \(schemaID)，不是双拼方案。鹤影的键位还原只适用于双拼："
                + "请在鼠须管中切换到要接入的双拼方案后再安装"
        case .schemaUnverifiable(let reason):
            return "无法可靠确认当前启用的方案：\(reason)。鹤影不会按猜测的路径写入配置；"
                + "请先在鼠须管中启用并切换到小鹤双拼（如雾凇拼音的 double_pinyin_flypy），"
                + "或把 default 配置里的 schema_list 整理成「- schema: 方案ID」形式后重试"
        }
    }
}

/// 当前双拼方案的识别结果。
///
/// `previously_selected_schema`（librime Switcher 写入 user.yaml）只是持久化的
/// 选择记录，不是绝对权威的「唯一当前方案」：按 librime `Switcher::CreateSchema`
/// 的语义，该记录只有在仍是当前有效 schema_list 成员时才会被引擎采信；
/// `switcher/fix_schema_list_order` 开启时引擎完全不读它。
public enum RimeSchemaDetection: Equatable, Sendable {
    /// user.yaml 记录的选择仍在有效 schema_list 中（且属于双拼），可采信。
    case confirmed(String)
    /// 无可采信记录，但有效 schema_list 中恰好只有一个双拼候选，可安全认定。
    case unique(String)
    /// 多个双拼候选且无可采信记录：不能替用户猜测，需要确认。
    case ambiguous([String])
    /// 按 librime `Switcher::CreateSchema` 语义算出的启动方案不是双拼方案。
    case notDoublePinyin(String)
    /// 配置无法可靠解析（首项带 case 条件、不支持的 YAML 结构、user.yaml 损坏等）。
    case unverifiable(String)
    /// 读不到有效 schema_list。
    case unavailable
}

/// Rime 环境检测与插件安装 / 卸载器。所有写入前先备份，注入带 [HeYing] 标记，可精准移除。
public final class RimePluginManager {
    public let paths: RimePaths
    public let pluginSourceURL: URL
    private let fileManager: FileManager

    public init(paths: RimePaths = .production, pluginSourceURL: URL, fileManager: FileManager = .default) {
        self.paths = paths
        self.pluginSourceURL = pluginSourceURL
        self.fileManager = fileManager
    }

    public static func production() -> RimePluginManager {
        RimePluginManager(paths: .production, pluginSourceURL: resolvePluginSource())
    }

    public static func resolvePluginSource() -> URL {
        if let url = Bundle.main.url(forResource: "heying_notifier", withExtension: "lua", subdirectory: "rime") {
            return url
        }
        let direct = Bundle.main.bundleURL
            .appendingPathComponent("Contents/Resources/rime/heying_notifier.lua")
        if FileManager.default.fileExists(atPath: direct.path) {
            return direct
        }
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Resources/rime/heying_notifier.lua")
        if FileManager.default.fileExists(atPath: cwd.path) {
            return cwd
        }
        return URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Resources/rime/heying_notifier.lua")
    }

    public var pluginInstalled: Bool {
        fileManager.fileExists(atPath: paths.pluginFileURL.path)
    }

    public var installedManifestURL: URL {
        paths.appSupportDirectory.appendingPathComponent("install-manifest.json")
    }

    public func installedManifest() -> RimeInstalledManifest? {
        guard let data = try? Data(contentsOf: installedManifestURL) else { return nil }
        return try? JSONDecoder().decode(RimeInstalledManifest.self, from: data)
    }

    /// 连接状态。已连接以运行时事实为准；未连接时区分「装好了，等部署」与
    /// 「安装记录与当前 Rime 配置对不上，部署了也不会生效」。后者只看插件文件是否
    /// 存在会一直显示待连接，用户无从知道需要重新安装。
    public func status(runtimeConnected: Bool) -> RimePluginStatus {
        guard paths.squirrelInstalled else { return .squirrelNotInstalled }
        guard pluginInstalled else { return .pluginNotInstalled }
        if runtimeConnected { return .connected }
        return installNeedsRepair() ? .installNeedsRepair : .installedNotConnected
    }

    /// 安装有效性判定的缓存。`status()` 随每次快照发布调用，不能每次都读配置文件：
    /// 相关文件自上次判定后没有变化（lstat 的类型 / inode / 大小 / 修改时间都相同）
    /// 就复用结论。
    private struct InstallCheckCache {
        var manifestStamp: String
        var targets: [RimeInstalledManifest.ConfigurationTarget]
        var schemaID: String
        var configurationStamps: [String]
        var needsRepair: Bool
    }

    private var installCheckCache: InstallCheckCache?

    /// 安装对当前 Rime 配置是否已经失效。只在有确凿证据时成立：
    /// 1. 能确认当前启动的双拼方案，且不是安装清单记录的方案——插件只注入在旧方案
    ///    的配置里，重新部署也不会加载；
    /// 2. 清单记录的注入目标已不是带注入条目的普通文件（被删、被改名或注入被清掉）。
    /// 启动方案无法确认、当前不是双拼（原方案的安装没有失效）、没有清单或清单损坏
    /// （无法证明任何文件属于鹤影）时都不判定失效。
    private func installNeedsRepair() -> Bool {
        let manifestStamp = fileStamp(installedManifestURL.path)
        var targets: [RimeInstalledManifest.ConfigurationTarget] = []
        var schemaID = ""
        if let cache = installCheckCache, cache.manifestStamp == manifestStamp {
            targets = cache.targets
            schemaID = cache.schemaID
        } else if let manifest = installedManifest() {
            targets = manifest.allConfigurationTargets
            schemaID = manifest.schemaID
        }
        let configurationStamps = configurationStampPaths(targets: targets)
        if let cache = installCheckCache,
           cache.manifestStamp == manifestStamp,
           cache.configurationStamps == configurationStamps {
            return cache.needsRepair
        }

        let needsRepair = !targets.isEmpty
            && evaluateInstallNeedsRepair(targets: targets, schemaID: schemaID)
        installCheckCache = InstallCheckCache(
            manifestStamp: manifestStamp,
            targets: targets,
            schemaID: schemaID,
            configurationStamps: configurationStamps,
            needsRepair: needsRepair
        )
        return needsRepair
    }

    private func evaluateInstallNeedsRepair(
        targets: [RimeInstalledManifest.ConfigurationTarget],
        schemaID: String
    ) -> Bool {
        let detection = detectSchema()
        let startupSchemaID: String?
        switch detection {
        case .confirmed(let id), .unique(let id):
            startupSchemaID = id
        default:
            startupSchemaID = nil
        }
        if let startupSchemaID, startupSchemaID != schemaID { return true }
        for target in targets {
            guard pathKind(of: target.path) == .regular,
                  let data = try? Data(contentsOf: URL(fileURLWithPath: target.path)),
                  let text = String(data: data, encoding: .utf8),
                  RimeYAMLPatch.containsInjectedProcessor(text) else {
                return true
            }
        }
        return false
    }

    /// 影响安装有效性判定的全部文件：用户目录的 default / user 配置、各鼠须管包内的
    /// default 配置，以及清单记录的注入目标。
    private func configurationStampPaths(
        targets: [RimeInstalledManifest.ConfigurationTarget]
    ) -> [String] {
        let watched = [userDefaultURL.path, userDefaultCustomURL.path, userYAMLURL.path]
            + paths.installedSquirrelPaths.flatMap { bundle in
                [sharedDefaultURL(ofSquirrel: bundle), sharedDefaultCustomURL(ofSquirrel: bundle)]
                    .compactMap { $0?.path }
            }
            + targets.map(\.path)
        return watched.map { "\($0)\u{0}\(fileStamp($0))" }
    }

    /// lstat 语义的文件戳：类型、inode、大小、修改时间。只用于判断「自上次检查以来
    /// 是否变过」，不解析内容；读不到一律记为不存在。
    private func fileStamp(_ path: String) -> String {
        var status = stat()
        guard lstat(path, &status) == 0 else { return "-" }
        return [
            String(status.st_mode & S_IFMT),
            String(status.st_ino),
            String(status.st_size),
            String(status.st_mtimespec.tv_sec),
            String(status.st_mtimespec.tv_nsec),
        ].joined(separator: ":")
    }

    /// 识别当前双拼方案。安装必须依据该结果，任何无法确认的情形都拒绝，不写入猜测路径。
    ///
    /// 启动方案按 librime `Switcher::CreateSchema` 计算：`fix_schema_list_order` 关闭且
    /// user.yaml 的保存记录仍是有效列表中的无条件条目时用保存记录，否则用列表首项。
    /// 启动方案不是双拼即拒绝——列表里“碰巧有双拼候选”不等于正在使用它。
    public func detectSchema() -> RimeSchemaDetection {
        let configuration: EffectiveDefaultConfiguration
        let saved: String?
        do {
            configuration = try loadDefaultConfiguration()
            saved = try previouslySelectedSchemaID()
        } catch let error as ConfigurationReadError {
            return .unverifiable(error.reason)
        } catch {
            return .unverifiable("无法读取 Rime 配置")
        }

        guard !configuration.schemaList.isEmpty else { return .unavailable }

        let usesSavedRecord = !configuration.fixSchemaListOrder
            && saved.map({ saved in
                configuration.schemaList.contains(where: { $0.schemaID == saved && !$0.conditional })
            }) == true
        let startup: String
        if usesSavedRecord, let saved {
            startup = saved
        } else if let first = configuration.schemaList.first, !first.conditional {
            startup = first.schemaID
        } else {
            // 首项带 case 条件：引擎取第一个条件成立的条目，静态读取无法确认。
            return .unverifiable("schema_list 首项带 case: 条件，无法确认启动方案")
        }

        guard isDoublePinyinSchemaID(startup) else { return .notDoublePinyin(startup) }
        if usesSavedRecord { return .confirmed(startup) }

        // 保存记录被忽略或失效、只能回退列表首项时，要求列表里恰好只有这一个双拼候选；
        // 多个候选说明无从判断用户实际在用哪一个，拒绝替用户猜。
        var candidates: [String] = []
        for entry in configuration.schemaList
        where isDoublePinyinSchemaID(entry.schemaID) && !candidates.contains(entry.schemaID) {
            candidates.append(entry.schemaID)
        }
        if candidates == [startup] { return .unique(startup) }
        return .ambiguous(candidates)
    }

    /// 安装时使用的方案 ID；无法确认时抛错提示用户处理，绝不写入猜测路径。
    private func resolvedSchemaIDForInstall() throws -> String {
        switch detectSchema() {
        case .confirmed(let id), .unique(let id):
            return id
        case .ambiguous(let candidates):
            throw RimePluginError.schemaUndetermined(candidates)
        case .notDoublePinyin(let schemaID):
            throw RimePluginError.schemaNotDoublePinyin(schemaID)
        case .unverifiable(let reason):
            throw RimePluginError.schemaUnverifiable(reason)
        case .unavailable:
            throw RimePluginError.schemaUnverifiable(Self.unavailableSchemaListReason)
        }
    }

    @discardableResult
    public func install() throws -> RimeInstallResult {
        guard paths.squirrelInstalled else { throw RimePluginError.squirrelNotInstalled }
        // 与事务内路径一致：插件源必须是可读普通文件，目录形态直接拒绝。
        guard pathKind(of: pluginSourceURL.path) == .regular,
              fileManager.fileExists(atPath: pluginSourceURL.path) else {
            throw RimePluginError.pluginSourceMissing(pluginSourceURL.path)
        }

        let schemaID = try resolvedSchemaIDForInstall()
        let targetURL = paths.rimeUserDirectory.appendingPathComponent("\(schemaID).custom.yaml")

        // 事务前先完整读取既有安装清单（fail-closed），确定需要迁移的旧注入目标。
        // 旧目标与新目标同路径时无需迁移；清单中的重复路径按路径去重，
        // 避免迁移时对同一路径操作两次（第二次必然失败）。
        let existingManifest = try readInstalledManifestForTransaction()
        var seenMigrationPaths = Set<String>()
        let migrationTargets = (existingManifest?.allConfigurationTargets ?? [])
            .filter { $0.path != targetURL.path && seenMigrationPaths.insert($0.path).inserted }

        // 事务：动手前用 lstat 语义记录每一条将被修改路径的真实类型与内容。
        // 只有「不存在」与「可读普通文件」允许进入事务；目录、符号链接、特殊文件、
        // 不可读文件一律 fail-closed，绝不把读取失败当成「原本不存在」。
        let targetState = try captureState(of: targetURL, role: .configuration)
        var migrationStates: [(target: RimeInstalledManifest.ConfigurationTarget, state: CapturedFileState)] = []
        for target in migrationTargets {
            let state = try captureState(of: URL(fileURLWithPath: target.path), role: .configuration)
            migrationStates.append((target, state))
        }
        let pluginState = try captureState(of: paths.pluginFileURL, role: .plugin)
        let manifestState = try captureState(of: installedManifestURL, role: .manifest)

        // 所有权校验必须先于任何写入（含备份）：没有清单证明同名插件属于鹤影时，
        // 整个事务拒绝执行，预存文件逐字节保留。
        try verifyPluginOwnership(pluginState, manifest: existingManifest)

        // 全部写入点的父目录链校验同样先于任何磁盘变更（含备份）：
        // 中间组件为符号链接 / 特殊文件时事务不得穿透写入（fail-closed）。
        try validateWritableDirectoryChain(to: paths.pluginFileURL.deletingLastPathComponent())
        try validateWritableDirectoryChain(to: targetURL.deletingLastPathComponent())
        try validateWritableDirectoryChain(to: installedManifestURL.deletingLastPathComponent())

        let originalCustom: String
        if let data = targetState.data {
            guard let text = String(data: data, encoding: .utf8) else {
                throw RimePluginError.configurationUnreadable("\(targetURL.path)：不是有效的 UTF-8 文本")
            }
            originalCustom = text
        } else {
            originalCustom = ""
        }
        let alreadyInstalled = RimeYAMLPatch.containsInjectedProcessor(originalCustom)
        let patchedCustom = alreadyInstalled
            ? originalCustom
            : try RimeYAMLPatch.injectProcessor(into: originalCustom, createdNewFile: !targetState.existed, path: targetURL.path)

        do {
            let backupFiles = migrationStates.map { $0.state.url }
                + [targetURL, paths.pluginFileURL]
                + (manifestState.existed ? [installedManifestURL] : [])
            let backupDirectory = try backup(files: backupFiles)

            // 1. 迁移：精确撤销旧方案的注入。只动成对标记块，保留用户后来添加的
            //    内容；未带注入的旧目标文件原样跳过。
            for (target, state) in migrationStates where state.existed {
                guard let data = state.data,
                      let text = String(data: data, encoding: .utf8) else {
                    throw RimePluginError.configurationUnreadable("\(target.path)：迁移时无法解码为 UTF-8")
                }
                let removal = RimeYAMLPatch.removeProcessor(from: text)
                if removal.trimmedRemaining.isEmpty {
                    // 只有鹤影生成的文件（含 generatedMarker）才允许在清空后删除；
                    // 预存的用户文件即使内容只剩裸 patch: 也不得删除。
                    if text.contains(RimeYAMLPatch.generatedMarker) {
                        do {
                            try fileManager.removeItem(at: state.url)
                        } catch {
                            throw RimePluginError.pluginWriteFailed(
                                "迁移删除 \(state.url.path)：\(error.localizedDescription)"
                            )
                        }
                    }
                } else if removal.content != text {
                    do {
                        try removal.content.write(to: state.url, atomically: true, encoding: .utf8)
                    } catch {
                        throw RimePluginError.pluginWriteFailed(
                            "迁移撤销注入 \(state.url.path)：\(error.localizedDescription)"
                        )
                    }
                }
            }

            // 中间目录组件是符号链接 / 特殊文件时，最终路径的 lstat 校验会被
            // 穿透写入绕过：写入前先校验父目录链（fail-closed）。
            try validateWritableDirectoryChain(to: paths.pluginFileURL.deletingLastPathComponent())
            do {
                try fileManager.createDirectory(
                    at: paths.pluginFileURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                if pluginState.existed {
                    try fileManager.removeItem(at: paths.pluginFileURL)
                }
                try fileManager.copyItem(at: pluginSourceURL, to: paths.pluginFileURL)
            } catch {
                throw RimePluginError.pluginWriteFailed(
                    "\(paths.pluginFileURL.path)：\(error.localizedDescription)"
                )
            }

            if !alreadyInstalled {
                try validateWritableDirectoryChain(to: targetURL.deletingLastPathComponent())
                do {
                    try fileManager.createDirectory(
                        at: paths.rimeUserDirectory,
                        withIntermediateDirectories: true
                    )
                    try patchedCustom.write(to: targetURL, atomically: true, encoding: .utf8)
                } catch {
                    throw RimePluginError.pluginWriteFailed(
                        "\(targetURL.path)：\(error.localizedDescription)"
                    )
                }
            }

            try writeInstalledManifest(
                schemaID: schemaID,
                configurationURL: targetURL,
                configurationExistedBefore: targetState.existed
            )

            return RimeInstallResult(
                pluginPath: paths.pluginFileURL,
                configurationPath: targetURL,
                backupDirectory: backupDirectory,
                changedFiles: migrationStates.map { $0.state.url.path }
                    + [targetURL.path, paths.pluginFileURL.path],
                schemaID: schemaID,
                alreadyInstalled: alreadyInstalled,
                needsRedeploy: true
            )
        } catch {
            try rollback(
                [pluginState] + migrationStates.map { $0.state } + [targetState, manifestState],
                originalError: error
            )
            throw error
        }
    }

    @discardableResult
    public func uninstall() throws -> RimeInstallResult {
        // 卸载以安装清单记录的全部配置目标为准；清单损坏或不可读时 fail-closed，
        // 绝不猜测清理范围（可能留下旧方案注入残留）。没有清单同样拒绝：
        // 无法证明任何文件属于鹤影，也不按猜测的方案路径改动配置。
        guard let manifest = try readInstalledManifestForTransaction() else {
            throw RimePluginError.pluginOwnershipUnproven(paths.pluginFileURL.path)
        }
        let targets = manifest.allConfigurationTargets
        let schemaID = manifest.schemaID
        var seenPaths = Set<String>()
        let targetURLs = targets
            .map { URL(fileURLWithPath: $0.path) }
            .filter { seenPaths.insert($0.path).inserted }

        // 事务快照（lstat 语义，fail-closed）：插件、全部配置目标、安装清单。
        let targetStates = try targetURLs.map { try captureState(of: $0, role: .configuration) }
        let pluginState = try captureState(of: paths.pluginFileURL, role: .plugin)
        let manifestState = try captureState(of: installedManifestURL, role: .manifest)

        // 清单记录了安装时插件的精确内容；用户之后改过插件就拒绝自动删除。
        try verifyPluginOwnership(pluginState, manifest: manifest)

        // 与安装对称：任何磁盘变更（含备份）之前校验全部写入点的父目录链。
        try validateWritableDirectoryChain(to: paths.pluginFileURL.deletingLastPathComponent())
        for url in targetURLs {
            try validateWritableDirectoryChain(to: url.deletingLastPathComponent())
        }
        try validateWritableDirectoryChain(to: installedManifestURL.deletingLastPathComponent())

        do {
            let backupFiles = targetStates.map { $0.url }
                + [paths.pluginFileURL]
                + (manifestState.existed ? [installedManifestURL] : [])
            let backupDirectory = try backup(files: backupFiles)

            if pluginState.existed {
                do {
                    try fileManager.removeItem(at: paths.pluginFileURL)
                } catch {
                    throw RimePluginError.pluginWriteFailed(
                        "删除 \(paths.pluginFileURL.path)：\(error.localizedDescription)"
                    )
                }
            }

            for state in targetStates where state.existed {
                do {
                    guard let data = state.data,
                          let text = String(data: data, encoding: .utf8) else {
                        throw RimePluginError.configurationUnreadable(
                            "\(state.url.path)：不是有效的 UTF-8 文本"
                        )
                    }
                    let removal = RimeYAMLPatch.removeProcessor(from: text)
                    if removal.trimmedRemaining.isEmpty {
                        // 只有鹤影生成的文件（含 generatedMarker）才允许在清空后删除；
                        // 预存的用户文件即使清理后无剩余内容也保持存在。
                        if text.contains(RimeYAMLPatch.generatedMarker) {
                            try fileManager.removeItem(at: state.url)
                        }
                    } else if removal.content != text {
                        try removal.content.write(to: state.url, atomically: true, encoding: .utf8)
                    }
                } catch let error as RimePluginError {
                    throw error
                } catch {
                    throw RimePluginError.pluginWriteFailed(
                        "\(state.url.path)：\(error.localizedDescription)"
                    )
                }
            }

            if manifestState.existed {
                do {
                    try fileManager.removeItem(at: installedManifestURL)
                } catch {
                    throw RimePluginError.manifestFailed(
                        "移除 \(installedManifestURL.path)：\(error.localizedDescription)"
                    )
                }
            }

            return RimeInstallResult(
                pluginPath: paths.pluginFileURL,
                configurationPath: targetURLs.first ?? paths.rimeUserDirectory,
                backupDirectory: backupDirectory,
                changedFiles: targetStates.map { $0.url.path } + [paths.pluginFileURL.path],
                schemaID: schemaID,
                alreadyInstalled: false,
                needsRedeploy: true
            )
        } catch {
            try rollback(
                [pluginState] + targetStates + [manifestState],
                originalError: error
            )
            throw error
        }
    }

    // MARK: - Private

    /// lstat 语义下的路径类型。符号链接不跟随，无法验证的状态一律按特殊文件处理。
    private enum PathKind: Equatable {
        case none
        case regular
        case directory
        case symlink
        case special

        var localizedDescription: String {
            switch self {
            case .none: return "不存在"
            case .regular: return "普通文件"
            case .directory: return "目录"
            case .symlink: return "符号链接"
            case .special: return "特殊文件"
            }
        }
    }

    /// lstat 判定路径类型：不跟随符号链接；除 ENOENT 外的 lstat 失败（如权限不足）
    /// 视为无法验证，按特殊文件 fail-closed 处理。
    private func pathKind(of path: String) -> PathKind {
        var status = stat()
        guard lstat(path, &status) == 0 else {
            return errno == ENOENT ? .none : .special
        }
        switch status.st_mode & S_IFMT {
        case S_IFREG: return .regular
        case S_IFDIR: return .directory
        case S_IFLNK: return .symlink
        default: return .special
        }
    }

    /// 写入前的目录链校验：从主目录到目标目录（含目标自身）的每一级现存组件
    /// 都必须是真实目录。中间组件是符号链接 / 特殊文件时，最终路径的 lstat
    /// 判定会被穿透写入绕过（例如把 `~/Library/Rime/lua` 换成指向外部的链接，
    /// 复制就会落到链接目标），一律 fail-closed 拒绝；文件目标请传入其父目录，
    /// 文件本身由 captureState 单独判定；尚不存在的组件由 createDirectory 创建。
    private func validateWritableDirectoryChain(to target: URL) throws {
        let home = paths.homeDirectory.standardizedFileURL.path
        let standardized = target.standardizedFileURL.path
        guard standardized.hasPrefix(home + "/") else {
            throw RimePluginError.unsupportedPathState(standardized, "目标不在主目录内")
        }
        var prefix = home
        for component in standardized.dropFirst(home.count + 1).split(separator: "/") {
            prefix = prefix + "/" + String(component)
            switch pathKind(of: prefix) {
            case .none:
                // 之后各级尚不存在，由 createDirectory 创建。
                return
            case .directory:
                continue
            case let kind:
                throw RimePluginError.unsupportedPathState(prefix, kind.localizedDescription)
            }
        }
    }

    private enum CaptureRole {
        case configuration
        case plugin
        case manifest
    }

    private struct CapturedFileState {
        let url: URL
        /// lstat 验证过的「原本是普通文件」状态；目录 / 符号链接 / 特殊文件根本不会进入事务。
        let existed: Bool
        let data: Data?
    }

    /// 事务快照。只有「不存在」与「可读普通文件」两种状态允许继续：
    /// 目录、符号链接、特殊文件与不可读文件一律 fail-closed 中止，
    /// 绝不把「读取失败」当成「原本不存在」（否则回滚可能误删预存内容）。
    private func captureState(of url: URL, role: CaptureRole) throws -> CapturedFileState {
        switch pathKind(of: url.path) {
        case .none:
            return CapturedFileState(url: url, existed: false, data: nil)
        case .regular:
            do {
                return CapturedFileState(url: url, existed: true, data: try Data(contentsOf: url))
            } catch {
                switch role {
                case .manifest:
                    throw RimePluginError.manifestFailed(
                        "安装清单不可读：\(url.path)：\(error.localizedDescription)"
                    )
                case .configuration:
                    throw RimePluginError.configurationUnreadable(
                        "\(url.path)：\(error.localizedDescription)"
                    )
                case .plugin:
                    throw RimePluginError.pluginWriteFailed(
                        "读取 \(url.path)：\(error.localizedDescription)"
                    )
                }
            }
        case let kind:
            throw RimePluginError.unsupportedPathState(url.path, kind.localizedDescription)
        }
    }

    /// 插件文件所有权判定。目标路径上已有文件时，只有「安装清单记录了同一路径、
    /// 且清单哈希与当前内容一致」才证明它属于鹤影，允许覆盖（重装）或删除（卸载）。
    /// 没有清单、清单指向别的路径、或哈希不符（安装后被改过）一律拒绝——
    /// 文件内容与随应用打包的插件相同也不算证明。必须先于任何写入（含备份）调用，
    /// 拒绝时事务尚未产生任何副作用。
    private func verifyPluginOwnership(
        _ pluginState: CapturedFileState,
        manifest: RimeInstalledManifest?
    ) throws {
        guard pluginState.existed else { return }
        guard let manifest else {
            throw RimePluginError.pluginOwnershipUnproven(paths.pluginFileURL.path)
        }
        guard manifest.pluginPath == paths.pluginFileURL.path,
              let data = pluginState.data,
              sha256(data) == manifest.pluginSHA256 else {
            throw RimePluginError.installedFileModified(paths.pluginFileURL.path)
        }
    }

    /// 事务用清单读取：lstat 校验 + 严格 JSON 解码。损坏或不可读一律 fail-closed，
    /// 绝不静默当作「不存在」继续事务（那会丢失旧注入目标记录，导致卸载残留）。
    private func readInstalledManifestForTransaction() throws -> RimeInstalledManifest? {
        switch pathKind(of: installedManifestURL.path) {
        case .none:
            return nil
        case .regular:
            guard let data = try? Data(contentsOf: installedManifestURL),
                  let manifest = try? JSONDecoder().decode(RimeInstalledManifest.self, from: data) else {
                throw RimePluginError.manifestFailed(
                    "安装清单损坏或不可读：\(installedManifestURL.path)；请手动检查后重试"
                )
            }
            return manifest
        case let kind:
            throw RimePluginError.unsupportedPathState(
                installedManifestURL.path,
                kind.localizedDescription
            )
        }
    }

    /// 恢复快照（先改的后恢复）；任一项恢复失败都如实抛错，绝不静默吞掉。
    /// 内容未变化的文件直接跳过。恢复「原本不存在」时只精确移除普通文件；
    /// 发现目录 / 符号链接 / 特殊文件一律拒绝递归删除并如实报告。
    private func restoreStates(_ states: [CapturedFileState]) throws {
        var failures: [String] = []
        for state in states.reversed() {
            do {
                if let data = state.data {
                    if pathKind(of: state.url.path) == .regular,
                       let current = try? Data(contentsOf: state.url),
                       current == data {
                        continue
                    }
                    // 回写同样不穿透符号链接中间目录（安装后目录被换成链接的极端情形）。
                    try validateWritableDirectoryChain(to: state.url.deletingLastPathComponent())
                    try data.write(to: state.url, options: .atomic)
                } else {
                    switch pathKind(of: state.url.path) {
                    case .none:
                        continue
                    case .regular, .symlink:
                        // 普通文件：本事务创建 / 替换的产物，精确移除。
                        // 符号链接：只移除链接本身，不动目标。
                        try fileManager.removeItem(at: state.url)
                    case let kind:
                        failures.append("拒绝移除 \(state.url.path)：该路径现在是\(kind.localizedDescription)")
                    }
                }
            } catch {
                failures.append("\(state.url.path)：\(error.localizedDescription)")
            }
        }
        if !failures.isEmpty {
            throw RimePluginError.rollbackFailed(failures.joined(separator: "；"))
        }
    }

    /// 回滚并抛错：回滚本身失败时优先报告回滚失败，但保留原始错误信息。
    private func rollback(_ states: [CapturedFileState], originalError: Error) throws {
        do {
            try restoreStates(states)
        } catch {
            throw RimePluginError.rollbackFailed(
                "\(error.localizedDescription)；原始错误：\(originalError.localizedDescription)"
            )
        }
    }

    // MARK: - 方案识别的配置读取

    /// 方案识别需要的有效 default 配置。每份鼠须管各推一次，结论必须一致才采信。
    private struct EffectiveDefaultConfiguration: Equatable {
        var schemaList: [SchemaListEntry]
        var fixSchemaListOrder: Bool
    }

    private struct SchemaListEntry: Equatable {
        var schemaID: String
        /// 带 `case:` 条件的条目：是否生效要在运行时求值，静态读取无法确认。
        var conditional: Bool
    }

    private enum ConfigurationReadError: Error {
        /// 路径存在但读不出来，或不是合法的 UTF-8 文本。
        case unreadable(String)
        /// 文本无法按 YAML 子集可靠解析，或使用了无法求值的指令。
        case unparsable(String)
        /// 同一配置有多个来源，各自读出的结论不一致。
        case conflicting(String)

        var reason: String {
            switch self {
            case .unreadable(let reason), .unparsable(let reason), .conflicting(let reason):
                return reason
            }
        }
    }

    private var userDefaultURL: URL {
        paths.rimeUserDirectory.appendingPathComponent("default.yaml")
    }

    private var userDefaultCustomURL: URL {
        paths.rimeUserDirectory.appendingPathComponent("default.custom.yaml")
    }

    private var userYAMLURL: URL {
        paths.rimeUserDirectory.appendingPathComponent("user.yaml")
    }

    /// 鼠须管应用包的数据目录。新版把 default.yaml 直接放在 Contents/SharedSupport 下，
    /// 旧版多一层 rime-data：以哪一处放着 default.yaml 为准。
    private func sharedSupportDirectory(ofSquirrel bundle: URL) -> URL? {
        let sharedSupport = bundle.appendingPathComponent("Contents/SharedSupport", isDirectory: true)
        if pathKind(of: sharedSupport.appendingPathComponent("default.yaml").path) != .none {
            return sharedSupport
        }
        let legacy = sharedSupport.appendingPathComponent("rime-data", isDirectory: true)
        if pathKind(of: legacy.appendingPathComponent("default.yaml").path) != .none {
            return legacy
        }
        return nil
    }

    /// 数据包自带的 default 配置。每份实际存在的鼠须管各有一份
    /// （brew 默认装在 /Library，也可能只装在用户目录下）。
    private func sharedDefaultURL(ofSquirrel bundle: URL) -> URL? {
        sharedSupportDirectory(ofSquirrel: bundle)?.appendingPathComponent("default.yaml")
    }

    private func sharedDefaultCustomURL(ofSquirrel bundle: URL) -> URL? {
        sharedSupportDirectory(ofSquirrel: bundle)?.appendingPathComponent("default.custom.yaml")
    }

    private static let unavailableSchemaListReason =
        "读不到有效的 schema_list（鼠须管数据目录中没有 default.yaml，或列表为空）"

    /// 读取有效的 default 配置。与 librime 的分层规则对齐：
    /// 1. `default.yaml` 只加载搜索路径上的第一个文件——用户目录的存在时整体遮蔽
    ///    数据包里的同名文件，而不是逐键合并；
    /// 2. `default.custom.yaml` 的 `patch` 以 `PatchLiteral` 逐键覆盖到上一层的节点上
    ///    （`AutoPatchConfigPlugin`），高优先级 patch 里写了的键就是最终值。
    /// 任何一层读不出来或解析不了都抛错，由调用方拒绝安装，不回退到猜测。
    private func loadDefaultConfiguration() throws -> EffectiveDefaultConfiguration {
        // 每份实际存在的鼠须管各推一次。运行中的进程只读自己包内的数据目录，而鹤影
        // 无从得知是哪一份：两处各装一份时，只有两份配置推出的结论一致才采信。
        let bundles = paths.installedSquirrelPaths
        let variants: [URL?] = bundles.isEmpty ? [nil] : bundles.map { Optional($0) }
        var results: [EffectiveDefaultConfiguration] = []
        for bundle in variants {
            results.append(try loadDefaultConfiguration(fromSquirrel: bundle))
        }
        if let first = results.first, results.allSatisfy({ $0 == first }) {
            return first
        }
        throw ConfigurationReadError.conflicting(
            "系统级与用户级各装了一份鼠须管，且各自的 default 配置推出的方案列表不一致，无法确认实际运行的是哪一个"
        )
    }

    /// `bundle` 为 nil 表示没有鼠须管应用包，只读用户目录。
    private func loadDefaultConfiguration(fromSquirrel bundle: URL?) throws -> EffectiveDefaultConfiguration {
        var configuration = EffectiveDefaultConfiguration(schemaList: [], fixSchemaListOrder: false)
        var defaultCandidates = [userDefaultURL]
        var customCandidates = [userDefaultCustomURL]
        if let bundle {
            defaultCandidates += [sharedDefaultURL(ofSquirrel: bundle)].compactMap { $0 }
            customCandidates += [sharedDefaultCustomURL(ofSquirrel: bundle)].compactMap { $0 }
        }

        if let url = try firstReadableConfig(in: defaultCandidates) {
            let name = url.lastPathComponent
            let root = try parseConfigurationDocument(at: url)
            try rejectDirectives(in: root, file: name)
            if let list = root.child("schema_list") {
                configuration.schemaList = try schemaListEntries(from: list, file: name)
            }
            if let switcher = root.child("switcher") {
                try rejectDirectives(in: switcher, file: name)
                configuration.fixSchemaListOrder = boolValue(switcher.child("fix_schema_list_order"))
            }
        }

        if let url = try firstReadableConfig(in: customCandidates) {
            let name = url.lastPathComponent
            let root = try parseConfigurationDocument(at: url)
            try rejectDirectives(in: root, file: name)
            guard let patch = root.child("patch"), !patch.isNull else {
                return configuration
            }
            guard let pairs = patch.pairs else {
                throw ConfigurationReadError.unparsable("\(name)：patch 不是映射")
            }
            try rejectDirectives(in: patch, file: name)
            // librime 把 patch 读成 ConfigMap（std::map），PatchLiteral::Resolve 按键的
            // 字节序逐条应用，与 YAML 里的书写顺序无关。整表赋值与单槽位插入同时出现
            // 时应用顺序决定最终列表，必须与引擎一致，否则会认错启动方案。
            for pair in pairs.sorted(by: { $0.key.utf8.lexicographicallyPrecedes($1.key.utf8) }) {
                try applyPatch(pair, to: &configuration, file: name)
            }
        }
        return configuration
    }

    /// 按搜索顺序取第一个存在的配置文件；存在却不是可读普通文件时抛错而非跳过
    /// （librime 同样加载不到它，不能当作不存在而落到下一层）。
    private func firstReadableConfig(in urls: [URL]) throws -> URL? {
        for url in urls {
            switch pathKind(of: url.path) {
            case .none:
                continue
            case .regular:
                return url
            case let kind:
                throw ConfigurationReadError.unreadable(
                    "\(url.path) 是\(kind.localizedDescription)，无法读取"
                )
            }
        }
        return nil
    }

    private func parseConfigurationDocument(at url: URL) throws -> RimeYAMLNode {
        guard let data = try? Data(contentsOf: url),
              let text = String(data: data, encoding: .utf8) else {
            throw ConfigurationReadError.unreadable("\(url.path) 不是可读的 UTF-8 文本")
        }
        do {
            return try RimeYAMLReader.parse(text)
        } catch let error as RimeYAMLError {
            throw ConfigurationReadError.unparsable(
                "\(url.lastPathComponent) 含无法可靠解析的 YAML 结构：\(error.reason)"
            )
        }
    }

    /// `__include` / `__patch` 等编译指令会改写其所在节点，无法静态求值。
    private func rejectDirectives(in node: RimeYAMLNode, file: String) throws {
        for pair in node.pairs ?? [] where pair.key.hasPrefix("__") {
            throw ConfigurationReadError.unparsable(
                "\(file) 使用了 \(pair.key) 指令，无法静态确认其最终配置"
            )
        }
    }

    private func schemaListEntries(from node: RimeYAMLNode, file: String) throws -> [SchemaListEntry] {
        guard let items = node.items else {
            throw ConfigurationReadError.unparsable("\(file)：schema_list 不是列表")
        }
        return items.compactMap { schemaListEntry(from: $0) }
    }

    /// librime `ConfigValue::GetBool`：只认 true / false，其余取值保持默认 false。
    private func boolValue(_ node: RimeYAMLNode?) -> Bool {
        node?.scalar?.lowercased() == "true"
    }

    /// 把一条 patch 应用到方案识别关心的两个键上；其余键与识别无关，忽略。
    private func applyPatch(
        _ pair: RimeYAMLPair,
        to configuration: inout EffectiveDefaultConfiguration,
        file: String
    ) throws {
        let rawKey = pair.key
        // librime `ConfigData::SplitPath` 会去掉 patch 键的全部前导斜杠：
        // "/schema_list" 与 "schema_list" 对引擎完全等效，这里先归一化再分发，
        // 避免把引擎实际会应用的键静默忽略、让有效配置判定与引擎分歧。
        let key = String(rawKey.drop(while: { $0 == "/" }))
        let unsupported = ConfigurationReadError.unparsable("\(file)：无法确认 patch 键「\(rawKey)」对方案识别的影响")

        if key == "schema_list" {
            configuration.schemaList = try schemaListEntries(from: pair.value, file: file)
        } else if key == "schema_list/+" {
            configuration.schemaList += try schemaListEntries(from: pair.value, file: file)
        } else if key.hasPrefix("schema_list/") {
            configuration.schemaList = try applySchemaListEdit(
                key: String(key.dropFirst("schema_list/".count)),
                value: pair.value,
                to: configuration.schemaList,
                file: file
            )
        } else if key == "switcher" {
            try rejectDirectives(in: pair.value, file: file)
            configuration.fixSchemaListOrder = boolValue(pair.value.child("fix_schema_list_order"))
        } else if key == "switcher/+" {
            try rejectDirectives(in: pair.value, file: file)
            if let value = pair.value.child("fix_schema_list_order") {
                configuration.fixSchemaListOrder = boolValue(value)
            }
        } else if key == "switcher/fix_schema_list_order" {
            configuration.fixSchemaListOrder = boolValue(pair.value)
        } else if key.hasPrefix("switcher/fix_schema_list_order") {
            // 追加 / 等值赋值 / 更深层路径等写法含义不确定。
            throw unsupported
        }
    }

    /// librime 列表 patch 语义（`ConfigCowRef<ConfigList>::Write` →
    /// `ConfigData::ResolveListIndex` + `ConfigList::SetAt/Insert`）：patch 的值节点写入
    /// 列表的**单个槽位**。`@before` / `@after` 先在目标位置插入占位再写入，所以值是
    /// 一个条目映射时等于插入一条；值是列表时槽位里是嵌套列表，Switcher 会跳过它，
    /// 其效果不在方案识别可确认的范围内，一律拒绝。
    private func applySchemaListEdit(
        key: String,
        value: RimeYAMLNode,
        to list: [SchemaListEntry],
        file: String
    ) throws -> [SchemaListEntry] {
        let unsupported = ConfigurationReadError.unparsable(
            "\(file)：无法确认 patch 键「schema_list/\(key)」对方案列表的影响"
        )
        guard key.hasPrefix("@"), value.pairs != nil else { throw unsupported }

        // librime ResolveListIndex：next 从列表末尾起算；before / after 先插入占位。
        var index = 0
        var insertsSlot = false
        var rest = String(key.dropFirst())
        if rest.hasPrefix("next") {
            rest.removeFirst(4)
            index = list.count
        } else if rest.hasPrefix("before") {
            rest.removeFirst(6)
            insertsSlot = true
        } else if rest.hasPrefix("after") {
            rest.removeFirst(5)
            index = 1
            insertsSlot = true
        }
        if rest.hasPrefix(" ") { rest.removeFirst() }
        if rest == "last" {
            guard !key.hasPrefix("@next") else { throw unsupported }
            let base = index + list.count
            index = base == 0 ? 0 : base - 1
        } else {
            guard !rest.isEmpty, rest.allSatisfy(\.isNumber), let offset = Int(rest) else {
                throw unsupported
            }
            index += offset
        }
        // 越界写入会先补空位（ConfigList::SetAt 的 resize），其结果无法确认。
        guard index <= list.count else { throw unsupported }
        guard let entry = schemaListEntry(from: value) else { throw unsupported }
        var result = list
        if insertsSlot || index == list.count {
            result.insert(entry, at: index)
        } else {
            result[index] = entry
        }
        return result
    }

    /// 列表里的一个方案条目。不是映射或没有 schema 键时返回 nil
    /// （librime `ParseSchemaListEntry` 对这类条目直接跳过）。
    private func schemaListEntry(from item: RimeYAMLNode) -> SchemaListEntry? {
        guard let schemaID = item.child("schema")?.scalar, !schemaID.isEmpty else { return nil }
        // 只有 `case` 是列表时才逐项求值，且只看其中的标量项（`As<ConfigValue>`）。
        let conditions = item.child("case")?.items
        return SchemaListEntry(
            schemaID: schemaID,
            conditional: conditions?.contains { $0.scalar != nil } ?? false
        )
    }

    /// librime Switcher 切换方案时写入 user.yaml 的 `var/previously_selected_schema`：
    /// 持久化的选择记录（配合有效 schema_list 使用，见 `detectSchema()`）。
    /// 文件存在却读不出来时抛错：无法区分「没有记录」与「读不到记录」。
    private func previouslySelectedSchemaID() throws -> String? {
        guard let url = try firstReadableConfig(in: [userYAMLURL]) else { return nil }
        let root = try parseConfigurationDocument(at: url)
        guard let value = root.child("var").child("previously_selected_schema") else { return nil }
        if value.isNull { return nil }
        guard let text = value.scalar else {
            throw ConfigurationReadError.unparsable("user.yaml：previously_selected_schema 不是标量")
        }
        return text.isEmpty ? nil : text
    }

    private func isDoublePinyinSchemaID(_ id: String) -> Bool {
        let lowered = id.lowercased()
        return lowered.hasPrefix("double_pinyin") || lowered.contains("flypy")
    }

    private func backup(files: [URL]) throws -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        let stamp = formatter.string(from: Date())
        var directory = paths.backupsDirectory.appendingPathComponent(stamp, isDirectory: true)
        if fileManager.fileExists(atPath: directory.path) {
            directory = paths.backupsDirectory.appendingPathComponent("\(stamp)-\(UUID().uuidString.prefix(6))")
        }

        // 备份目录的父目录链同样先于任何写入校验：createDirectory 会顺着中间的符号
        // 链接在目标位置建目录，把用户的 Rime 配置内容写出鹤影目录之外。
        try validateWritableDirectoryChain(to: paths.backupsDirectory)

        do {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            try validateWritableDirectoryChain(to: directory)
            var entries: [RimeBackupManifest.FileEntry] = []
            for file in files {
                let existed = fileManager.fileExists(atPath: file.path)
                let data: Data?
                if existed {
                    // 文件存在却读不出来时必须中止；绝不能把“读取失败”当成空文件继续覆盖。
                    data = try Data(contentsOf: file)
                } else {
                    data = nil
                }
                let hash = data.map { sha256($0) }
                var backupPath: String?
                if let data {
                    let relative = relativePath(for: file)
                    let destination = directory.appendingPathComponent(relative)
                    try fileManager.createDirectory(
                        at: destination.deletingLastPathComponent(),
                        withIntermediateDirectories: true
                    )
                    try data.write(to: destination)
                    let written = try Data(contentsOf: destination)
                    guard sha256(written) == hash else {
                        throw RimePluginError.backupFailed("备份校验不一致：\(file.path)")
                    }
                    backupPath = destination.path
                }
                entries.append(RimeBackupManifest.FileEntry(
                    originalPath: file.path,
                    existed: existed,
                    sha256: hash,
                    backupPath: backupPath
                ))
            }
            let manifest = RimeBackupManifest(
                createdAt: ISO8601DateFormatter().string(from: Date()),
                files: entries
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(manifest)
            try data.write(to: directory.appendingPathComponent("manifest.json"))
            return directory
        } catch {
            try? fileManager.removeItem(at: directory)
            if let error = error as? RimePluginError {
                throw error
            }
            throw RimePluginError.backupFailed(error.localizedDescription)
        }
    }

    private func writeInstalledManifest(
        schemaID: String,
        configurationURL: URL,
        configurationExistedBefore: Bool
    ) throws {
        do {
            let pluginData = try Data(contentsOf: paths.pluginFileURL)
            let configurationData = try Data(contentsOf: configurationURL)
            let configurationSHA = sha256(configurationData)
            let manifest = RimeInstalledManifest(
                schemaID: schemaID,
                installedAt: ISO8601DateFormatter().string(from: Date()),
                pluginPath: paths.pluginFileURL.path,
                pluginSHA256: sha256(pluginData),
                configurationPath: configurationURL.path,
                configurationSHA256: configurationSHA,
                configurationExistedBefore: configurationExistedBefore,
                // 记录全部仍由鹤影维护的配置目标（当前实现只有最新方案一个目标；
                // 旧方案的注入已在本次事务中迁移撤销）。
                configurationTargets: [
                    RimeInstalledManifest.ConfigurationTarget(
                        schemaID: schemaID,
                        path: configurationURL.path,
                        sha256: configurationSHA,
                        existedBefore: configurationExistedBefore
                    )
                ]
            )
            try validateWritableDirectoryChain(to: installedManifestURL.deletingLastPathComponent())
            try fileManager.createDirectory(
                at: paths.appSupportDirectory,
                withIntermediateDirectories: true
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(manifest).write(to: installedManifestURL, options: .atomic)
        } catch {
            throw RimePluginError.manifestFailed(error.localizedDescription)
        }
    }

    private func relativePath(for file: URL) -> String {
        let rimePath = paths.rimeUserDirectory.standardizedFileURL.path
        let filePath = file.standardizedFileURL.path
        if filePath.hasPrefix(rimePath + "/") {
            return String(filePath.dropFirst(rimePath.count + 1))
        }
        return file.lastPathComponent
    }

    private func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

public enum RimeYAMLPatch {
    public static let processorLine = "\"engine/processors/@before 0\": lua_processor@*heying_notifier"
    public static let marker = "[HeYing]"
    public static let generatedMarker = "# [HeYing] generated file"

    public struct RemovalResult: Equatable, Sendable {
        public var content: String
        public var trimmedRemaining: String
    }

    public static func injectProcessor(into content: String, createdNewFile: Bool, path: String) throws -> String {
        if containsInjectedProcessor(content) {
            return content
        }

        var lines = content.components(separatedBy: "\n")
        var prefix = ""
        if createdNewFile {
            prefix = "\(generatedMarker) — 由鹤影安装；卸载插件时会安全移除注入条目。\n\n"
            lines = []
        }

        if let patchIndex = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "patch:" }) {
            let indent = indentationForPatchBody(lines: lines, after: patchIndex)
            let block = renderBlock(indent: indent)
            lines.insert(contentsOf: block, at: patchIndex + 1)
            return prefix + lines.joined(separator: "\n")
        }

        if let inlineIndex = lines.firstIndex(where: {
            let trimmed = $0.trimmingCharacters(in: .whitespaces)
            return trimmed.hasPrefix("patch:") && trimmed != "patch:"
        }) {
            let trimmed = lines[inlineIndex].trimmingCharacters(in: .whitespaces)
            guard trimmed == "patch: {}" else {
                throw RimePluginError.unsupportedInlinePatch(path)
            }
            lines[inlineIndex] = "patch:"
            lines.insert(contentsOf: renderBlock(indent: "  "), at: inlineIndex + 1)
            return prefix + lines.joined(separator: "\n")
        }

        var output = prefix + content
        if !output.isEmpty && !output.hasSuffix("\n") {
            output += "\n"
        }
        output += "# \(marker) begin\n"
        output += "patch:\n"
        output += "  \(processorLine)\n"
        output += "# \(marker) end\n"
        return output
    }

    /// 只在带成对 `# [HeYing] begin/end` 标记的块内识别注入；
    /// 文件的生成头或块外用户自己的同名处理器行不算我们注入的内容。
    public static func containsInjectedProcessor(_ content: String) -> Bool {
        let lines = content.components(separatedBy: "\n")
        var insideBlock = false
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == "# \(marker) begin" {
                insideBlock = true
            } else if trimmed == "# \(marker) end" {
                insideBlock = false
            } else if insideBlock && trimmed == processorLine {
                return true
            }
        }
        // 用户手工配置了同一处理器：同样视为已安装，避免注入重复键。
        return lines.contains { $0.trimmingCharacters(in: .whitespaces) == processorLine }
    }

    public static func removeProcessor(from content: String) -> RemovalResult {
        let lines = content.components(separatedBy: "\n")
        let generatedByUs = content.contains(generatedMarker)

        // 精确删除成对标记块；未闭合的 begin 不处理，避免吞掉用户后续配置。
        var excluded = Set<Int>()
        var blockStart: Int?
        for (index, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == "# \(marker) begin" {
                if blockStart == nil { blockStart = index }
            } else if trimmed == "# \(marker) end", let start = blockStart {
                for cursor in start...index { excluded.insert(cursor) }
                blockStart = nil
            }
        }

        var kept: [String] = []
        // 鹤影生成的文件头是 generatedMarker 或「generatedMarker + — 说明」；
        // 用户手写的、只以 marker 文本为前缀的其他行（如注释）必须保留。
        let generatedHeaderSuffix = generatedMarker + " —"
        for (index, line) in lines.enumerated() {
            if excluded.contains(index) { continue }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            // 生成文件头由鹤影创建；普通用户文件里出现的同名文本一律保留。
            if generatedByUs && (trimmed == generatedMarker || trimmed.hasPrefix(generatedHeaderSuffix)) { continue }
            // 仅当文件整体由鹤影生成时，清理可能残留的块外注入行。
            if generatedByUs && trimmed == processorLine { continue }
            kept.append(line)
        }

        // 注入条目移除后，原本只承载鹤影处理器的空 patch: 也应清理，避免留下无意义空补丁。
        var cleaned: [String] = []
        for (index, line) in kept.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == "patch:" {
                let indent = line.prefix(while: { $0 == " " || $0 == "\t" }).count
                var hasBody = false
                var cursor = index + 1
                while cursor < kept.count {
                    let next = kept[cursor]
                    let nextTrimmed = next.trimmingCharacters(in: .whitespaces)
                    if nextTrimmed.isEmpty {
                        cursor += 1
                        continue
                    }
                    let nextIndent = next.prefix(while: { $0 == " " || $0 == "\t" }).count
                    hasBody = nextIndent > indent
                    break
                }
                if !hasBody { continue }
            }
            cleaned.append(line)
        }

        let remaining = cleaned.joined(separator: "\n")
        return RemovalResult(
            content: remaining,
            trimmedRemaining: remaining.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    private static func renderBlock(indent: String) -> [String] {
        [
            "\(indent)# \(marker) begin",
            "\(indent)\(processorLine)",
            "\(indent)# \(marker) end"
        ]
    }

    private static func indentationForPatchBody(lines: [String], after index: Int) -> String {
        guard index + 1 < lines.count else { return "  " }
        for line in lines[(index + 1)...] {
            if line.trimmingCharacters(in: .whitespaces).isEmpty { continue }
            let leading = line.prefix(while: { $0 == " " || $0 == "\t" })
            if leading.isEmpty { return "  " }
            return String(leading)
        }
        return "  "
    }
}
