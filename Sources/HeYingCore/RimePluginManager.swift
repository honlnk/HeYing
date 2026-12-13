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

    public var squirrelInstalled: Bool {
        FileManager.default.fileExists(atPath: systemSquirrelPath.path)
            || FileManager.default.fileExists(atPath: userSquirrelPath.path)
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
    case connected

    public var displayName: String {
        switch self {
        case .squirrelNotInstalled: return "未安装鼠须管"
        case .pluginNotInstalled: return "插件未安装"
        case .installedNotConnected: return "已安装，待连接"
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
            return "\(path) 在安装后被修改过，鹤影不会自动删除它；请确认后手动处理"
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
    /// 有效 schema_list 中没有任何双拼方案：安装回退默认小鹤双拼（仅生成配置文件，不会破坏现有配置）。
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

    /// 仅供展示的猜测路径；安装 / 卸载走 `detectSchema()` 的严格判定，歧义时拒绝猜测。
    public var customConfigurationPath: URL {
        paths.rimeUserDirectory.appendingPathComponent("\(detectSchemaID()).custom.yaml")
    }

    public func status(runtimeConnected: Bool) -> RimePluginStatus {
        guard paths.squirrelInstalled else { return .squirrelNotInstalled }
        guard pluginInstalled else { return .pluginNotInstalled }
        return runtimeConnected ? .connected : .installedNotConnected
    }

    /// 识别当前双拼方案。安装 / 卸载必须依据该结果：
    /// 存在多个双拼候选且无可采信记录时返回 `.ambiguous`，调用方应拒绝猜测。
    public func detectSchema() -> RimeSchemaDetection {
        let schemaList = effectiveSchemaListIDs()
        let selected = previouslySelectedSchemaID()
        // librime Switcher::CreateSchema 语义：fix_schema_list_order 开启时完全不读
        // 保存记录；关闭时也只在记录仍是有效 schema_list 成员时采信（否则引擎回退
        // 列表首项）。目录中碰巧存在的 .schema.yaml 文件不参与判定。
        if !switcherFixesSchemaListOrder(),
           let selected, isDoublePinyinSchemaID(selected), schemaList.contains(selected) {
            return .confirmed(selected)
        }
        var candidates: [String] = []
        for id in schemaList where isDoublePinyinSchemaID(id) && !candidates.contains(id) {
            candidates.append(id)
        }
        if candidates.count == 1 { return .unique(candidates[0]) }
        if candidates.isEmpty { return .unavailable }
        return .ambiguous(candidates)
    }

    /// 仅供展示的最佳猜测；安装 / 卸载不依赖它做歧义判定（见 `detectSchema()`）。
    public func detectSchemaID() -> String {
        switch detectSchema() {
        case .confirmed(let id), .unique(let id):
            return id
        case .ambiguous(let candidates):
            return candidates[0]
        case .unavailable:
            return "double_pinyin_flypy"
        }
    }

    /// 安装时使用的方案 ID；歧义时抛错提示用户确认，绝不静默挑列表第一个。
    private func resolvedSchemaIDForInstall() throws -> String {
        switch detectSchema() {
        case .confirmed(let id), .unique(let id):
            return id
        case .unavailable:
            return "double_pinyin_flypy"
        case .ambiguous(let candidates):
            throw RimePluginError.schemaUndetermined(candidates)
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
        // 绝不猜测清理范围（可能留下旧方案注入残留）。
        let manifest = try readInstalledManifestForTransaction()
        let targets: [RimeInstalledManifest.ConfigurationTarget]
        let schemaID: String
        if let manifest {
            targets = manifest.allConfigurationTargets
            schemaID = manifest.schemaID
        } else {
            switch detectSchema() {
            case .confirmed(let id), .unique(let id):
                schemaID = id
            case .unavailable:
                schemaID = "double_pinyin_flypy"
            case .ambiguous(let candidates):
                throw RimePluginError.schemaUndetermined(candidates)
            }
            let customURL = paths.rimeUserDirectory.appendingPathComponent("\(schemaID).custom.yaml")
            targets = [RimeInstalledManifest.ConfigurationTarget(
                schemaID: schemaID,
                path: customURL.path,
                sha256: "",
                existedBefore: false
            )]
        }
        var seenPaths = Set<String>()
        let targetURLs = targets
            .map { URL(fileURLWithPath: $0.path) }
            .filter { seenPaths.insert($0.path).inserted }

        // 事务快照（lstat 语义，fail-closed）：插件、全部配置目标、安装清单。
        let targetStates = try targetURLs.map { try captureState(of: $0, role: .configuration) }
        let pluginState = try captureState(of: paths.pluginFileURL, role: .plugin)
        let manifestState = try captureState(of: installedManifestURL, role: .manifest)

        // 清单记录了安装时插件的精确内容；用户之后改过插件就拒绝自动删除。
        if let manifest, pluginState.existed, let pluginData = pluginState.data {
            guard sha256(pluginData) == manifest.pluginSHA256 else {
                throw RimePluginError.installedFileModified(paths.pluginFileURL.path)
            }
        }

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

    /// 当前有效 schema_list。读取顺序与 librime 的文件遮蔽规则对齐：
    /// 用户目录的 default.custom.yaml 以 patch 方式整体改写 schema_list，优先；
    /// 其次是用户 default.yaml（librime 按文件整体遮蔽系统同名配置，而非逐键合并，
    /// 因此用户 default.yaml 存在但未写 schema_list 时不会回退系统列表）；
    /// 最后回退鼠须管自带数据包中的 default.yaml。首个给出非空列表的来源生效。
    /// 目录里碰巧存在的 .schema.yaml 文件不参与判定——文件存在不代表方案被启用。
    /// 局限：带 `case:` 条件的列表条目无法解析（需要完整 YAML 求值），此处只认
    /// 常规的 `- schema: <id>` 条目；`schema_list: []` 空列表同样不可解析。
    private func effectiveSchemaListIDs() -> [String] {
        var sources = [
            paths.rimeUserDirectory.appendingPathComponent("default.custom.yaml"),
            paths.rimeUserDirectory.appendingPathComponent("default.yaml"),
        ]
        sources.append(
            paths.systemSquirrelPath
                .appendingPathComponent("Contents/SharedSupport/rime-data/default.yaml")
        )
        for url in sources {
            let ids = schemaListIDs(fromConfigurationAt: url)
            if !ids.isEmpty { return ids }
        }
        return []
    }

    private func schemaListIDs(fromConfigurationAt url: URL) -> [String] {
        guard pathKind(of: url.path) == .regular,
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        var ids: [String] = []
        for line in text.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("- schema:") else { continue }
            var value = trimmed.replacingOccurrences(of: "- schema:", with: "")
                .trimmingCharacters(in: .whitespaces)
            value = value.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            if !value.isEmpty { ids.append(value) }
        }
        return ids
    }

    /// `switcher/fix_schema_list_order` 开启时 librime 在引擎启动时完全忽略
    /// previously_selected_schema（见 Switcher::CreateSchema），保存记录不可采信。
    /// 读取范围与 effectiveSchemaListIDs 一致：用户 default.custom.yaml、用户
    /// default.yaml、鼠须管自带 default.yaml——该开关可能来自任何一层配置。
    private func switcherFixesSchemaListOrder() -> Bool {
        let sources = [
            paths.rimeUserDirectory.appendingPathComponent("default.custom.yaml"),
            paths.rimeUserDirectory.appendingPathComponent("default.yaml"),
            paths.systemSquirrelPath
                .appendingPathComponent("Contents/SharedSupport/rime-data/default.yaml"),
        ]
        for url in sources {
            guard pathKind(of: url.path) == .regular,
                  let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            for line in text.split(whereSeparator: \.isNewline) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                guard trimmed.contains("fix_schema_list_order") else { continue }
                let value = trimmed.split(separator: ":", maxSplits: 1).last?
                    .trimmingCharacters(in: .whitespaces)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\"'")) ?? ""
                if value.lowercased() == "true" { return true }
            }
        }
        return false
    }

    /// librime Switcher 切换方案时写入 user.yaml 的 `var/previously_selected_schema`：
    /// 持久化的选择记录（配合有效 schema_list 校验使用，见 `detectSchema()`）。
    private func previouslySelectedSchemaID() -> String? {
        let url = paths.rimeUserDirectory.appendingPathComponent("user.yaml")
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        for line in text.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("previously_selected_schema:") else { continue }
            var value = trimmed.replacingOccurrences(of: "previously_selected_schema:", with: "")
                .trimmingCharacters(in: .whitespaces)
            value = value.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            return value.isEmpty ? nil : value
        }
        return nil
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

        do {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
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
        for (index, line) in lines.enumerated() {
            if excluded.contains(index) { continue }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            // 生成文件头由鹤影创建；普通用户文件里出现的同名文本一律保留。
            if generatedByUs && trimmed.hasPrefix(generatedMarker) { continue }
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
