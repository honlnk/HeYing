import CryptoKit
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
    public var schemaID: String
    public var installedAt: String
    public var pluginPath: String
    public var pluginSHA256: String
    public var configurationPath: String
    public var configurationSHA256: String
    public var configurationExistedBefore: Bool

    public init(
        schemaID: String,
        installedAt: String,
        pluginPath: String,
        pluginSHA256: String,
        configurationPath: String,
        configurationSHA256: String,
        configurationExistedBefore: Bool
    ) {
        self.schemaID = schemaID
        self.installedAt = installedAt
        self.pluginPath = pluginPath
        self.pluginSHA256 = pluginSHA256
        self.configurationPath = configurationPath
        self.configurationSHA256 = configurationSHA256
        self.configurationExistedBefore = configurationExistedBefore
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
            return "写入安装清单失败：\(message)"
        }
    }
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

    public var customConfigurationPath: URL {
        paths.rimeUserDirectory.appendingPathComponent("\(detectSchemaID()).custom.yaml")
    }

    public func status(runtimeConnected: Bool) -> RimePluginStatus {
        guard paths.squirrelInstalled else { return .squirrelNotInstalled }
        guard pluginInstalled else { return .pluginNotInstalled }
        return runtimeConnected ? .connected : .installedNotConnected
    }

    /// 优先识别用户当前启用的双拼方案；默认回退小鹤双拼。
    public func detectSchemaID() -> String {
        let candidates = schemaIDsFromDefaultConfiguration()
        if let flypy = candidates.first(where: { $0.lowercased().contains("flypy") }) {
            return flypy
        }
        if let doublePinyin = candidates.first(where: { $0.lowercased().hasPrefix("double_pinyin") }) {
            return doublePinyin
        }

        let schemaFiles = (try? fileManager.contentsOfDirectory(
            at: paths.rimeUserDirectory,
            includingPropertiesForKeys: nil
        )) ?? []
        let names = schemaFiles
            .filter { $0.lastPathComponent.hasSuffix(".schema.yaml") }
            .map { $0.lastPathComponent.replacingOccurrences(of: ".schema.yaml", with: "") }
        if names.contains("double_pinyin_flypy") { return "double_pinyin_flypy" }
        if let flypy = names.first(where: { $0.lowercased().contains("flypy") }) { return flypy }
        if let anyDouble = names.first(where: { $0.lowercased().hasPrefix("double_pinyin") }) { return anyDouble }
        return "double_pinyin_flypy"
    }

    @discardableResult
    public func install() throws -> RimeInstallResult {
        guard paths.squirrelInstalled else { throw RimePluginError.squirrelNotInstalled }
        guard fileManager.fileExists(atPath: pluginSourceURL.path) else {
            throw RimePluginError.pluginSourceMissing(pluginSourceURL.path)
        }

        let schemaID = detectSchemaID()
        let customURL = paths.rimeUserDirectory.appendingPathComponent("\(schemaID).custom.yaml")
        let customExisted = fileManager.fileExists(atPath: customURL.path)
        let originalCustom = try readConfiguration(at: customURL) ?? ""
        let alreadyInstalled = RimeYAMLPatch.containsInjectedProcessor(originalCustom)
        let patchedCustom = alreadyInstalled
            ? originalCustom
            : try RimeYAMLPatch.injectProcessor(into: originalCustom, createdNewFile: !customExisted, path: customURL.path)

        let backupDirectory = try backup(files: [customURL, paths.pluginFileURL])

        try fileManager.createDirectory(
            at: paths.pluginFileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try? fileManager.removeItem(at: paths.pluginFileURL)
        try fileManager.copyItem(at: pluginSourceURL, to: paths.pluginFileURL)

        if !alreadyInstalled {
            try fileManager.createDirectory(
                at: paths.rimeUserDirectory,
                withIntermediateDirectories: true
            )
            try patchedCustom.write(to: customURL, atomically: true, encoding: .utf8)
        }

        try writeInstalledManifest(
            schemaID: schemaID,
            configurationURL: customURL,
            configurationExistedBefore: customExisted
        )

        return RimeInstallResult(
            pluginPath: paths.pluginFileURL,
            configurationPath: customURL,
            backupDirectory: backupDirectory,
            changedFiles: [customURL.path, paths.pluginFileURL.path],
            schemaID: schemaID,
            alreadyInstalled: alreadyInstalled,
            needsRedeploy: true
        )
    }

    @discardableResult
    public func uninstall() throws -> RimeInstallResult {
        let manifest = installedManifest()
        let schemaID = manifest?.schemaID ?? detectSchemaID()
        let customURL = manifest.map { URL(fileURLWithPath: $0.configurationPath) }
            ?? paths.rimeUserDirectory.appendingPathComponent("\(schemaID).custom.yaml")
        let customExisted = fileManager.fileExists(atPath: customURL.path)
        let originalCustom = try readConfiguration(at: customURL) ?? ""

        let backupDirectory = try backup(files: [customURL, paths.pluginFileURL])

        // 清单记录了安装时插件的精确内容；用户之后改过插件就拒绝自动删除。
        if let manifest, fileManager.fileExists(atPath: paths.pluginFileURL.path) {
            let currentData = try Data(contentsOf: paths.pluginFileURL)
            guard sha256(currentData) == manifest.pluginSHA256 else {
                throw RimePluginError.installedFileModified(paths.pluginFileURL.path)
            }
        }

        try? fileManager.removeItem(at: paths.pluginFileURL)

        if customExisted {
            let removal = RimeYAMLPatch.removeProcessor(from: originalCustom)
            if removal.trimmedRemaining.isEmpty {
                try? fileManager.removeItem(at: customURL)
            } else {
                try removal.content.write(to: customURL, atomically: true, encoding: .utf8)
            }
        }
        try? fileManager.removeItem(at: installedManifestURL)

        return RimeInstallResult(
            pluginPath: paths.pluginFileURL,
            configurationPath: customURL,
            backupDirectory: backupDirectory,
            changedFiles: [customURL.path, paths.pluginFileURL.path],
            schemaID: schemaID,
            alreadyInstalled: false,
            needsRedeploy: true
        )
    }

    // MARK: - Private

    private func schemaIDsFromDefaultConfiguration() -> [String] {
        var ids: [String] = []
        for filename in ["default.custom.yaml", "default.yaml"] {
            let url = paths.rimeUserDirectory.appendingPathComponent(filename)
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            for line in text.split(whereSeparator: \.isNewline) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                guard trimmed.hasPrefix("- schema:") else { continue }
                var value = trimmed.replacingOccurrences(of: "- schema:", with: "")
                    .trimmingCharacters(in: .whitespaces)
                value = value.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                if !value.isEmpty { ids.append(value) }
            }
        }
        return ids
    }

    private func readConfiguration(at url: URL) throws -> String? {
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        do {
            return try String(contentsOf: url, encoding: .utf8)
        } catch {
            throw RimePluginError.configurationUnreadable(
                "\(url.path)：\(error.localizedDescription)"
            )
        }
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
            let manifest = RimeInstalledManifest(
                schemaID: schemaID,
                installedAt: ISO8601DateFormatter().string(from: Date()),
                pluginPath: paths.pluginFileURL.path,
                pluginSHA256: sha256(pluginData),
                configurationPath: configurationURL.path,
                configurationSHA256: sha256(configurationData),
                configurationExistedBefore: configurationExistedBefore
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
