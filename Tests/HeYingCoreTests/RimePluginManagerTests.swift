import CryptoKit
import Foundation
import Testing
@testable import HeYingCore

@Suite("Rime 插件安装与卸载")
struct RimePluginManagerTests {
    private struct Environment {
        var home: URL
        var rime: URL
        var paths: RimePaths
        var manager: RimePluginManager
        var custom: URL
    }

    private static let packageRoot: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private func makeEnvironment() throws -> Environment {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("heying-rime-\(UUID().uuidString)", isDirectory: true)
        let rime = home.appendingPathComponent("Library/Rime", isDirectory: true)
        let squirrel = home.appendingPathComponent("Squirrel.app", isDirectory: true)
        try FileManager.default.createDirectory(at: rime, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: squirrel, withIntermediateDirectories: true)

        let paths = RimePaths(
            homeDirectory: home,
            rimeUserDirectory: rime,
            appSupportDirectory: home.appendingPathComponent("Library/Application Support/HeYing", isDirectory: true),
            systemSquirrelPath: squirrel,
            userSquirrelPath: home.appendingPathComponent("NoUserSquirrel.app")
        )
        let source = Self.packageRoot.appendingPathComponent("Resources/rime/heying_notifier.lua")
        let manager = RimePluginManager(paths: paths, pluginSourceURL: source)
        return Environment(
            home: home,
            rime: rime,
            paths: paths,
            manager: manager,
            custom: rime.appendingPathComponent("double_pinyin_flypy.custom.yaml")
        )
    }

    private func cleanup(_ environment: Environment) {
        try? FileManager.default.removeItem(at: environment.home)
    }

    private func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    @Test("四态连接状态")
    func connectionStates() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        #expect(environment.manager.status(runtimeConnected: false) == .pluginNotInstalled)

        let missingSquirrel = RimePaths(
            homeDirectory: environment.home,
            rimeUserDirectory: environment.rime,
            appSupportDirectory: environment.paths.appSupportDirectory,
            systemSquirrelPath: environment.home.appendingPathComponent("Missing.app"),
            userSquirrelPath: environment.home.appendingPathComponent("MissingUser.app")
        )
        let missingManager = RimePluginManager(
            paths: missingSquirrel,
            pluginSourceURL: Self.packageRoot.appendingPathComponent("Resources/rime/heying_notifier.lua")
        )
        #expect(missingManager.status(runtimeConnected: false) == .squirrelNotInstalled)

        _ = try environment.manager.install()
        #expect(environment.manager.status(runtimeConnected: false) == .installedNotConnected)
        #expect(environment.manager.status(runtimeConnected: true) == .connected)
    }

    @Test("空白目录：创建注入文件、备份、可重复安装与卸载清理")
    func installIntoEmptyDirectory() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        let first = try environment.manager.install()
        #expect(first.schemaID == "double_pinyin_flypy")
        #expect(first.needsRedeploy)
        #expect(!first.alreadyInstalled)
        #expect(FileManager.default.fileExists(atPath: first.pluginPath.path))
        let content = try String(contentsOf: first.configurationPath, encoding: .utf8)
        #expect(content.contains(RimeYAMLPatch.generatedMarker))
        #expect(content.contains("lua_processor@*heying_notifier"))
        #expect(content.contains("[HeYing] begin"))
        #expect(content.contains("[HeYing] end"))

        let manifestData = try Data(contentsOf: first.backupDirectory.appendingPathComponent("manifest.json"))
        let manifest = try JSONDecoder().decode(RimeBackupManifest.self, from: manifestData)
        #expect(manifest.files.count == 2)
        #expect(manifest.files.allSatisfy { !$0.existed })
        #expect(manifest.files.allSatisfy { $0.sha256 == nil })

        let second = try environment.manager.install()
        #expect(second.alreadyInstalled)
        let secondContent = try String(contentsOf: second.configurationPath, encoding: .utf8)
        #expect(secondContent.components(separatedBy: "lua_processor@*heying_notifier").count - 1 == 1)
        #expect(second.backupDirectory != first.backupDirectory)

        _ = try environment.manager.uninstall()
        #expect(!FileManager.default.fileExists(atPath: environment.paths.pluginFileURL.path))
        #expect(!FileManager.default.fileExists(atPath: environment.custom.path))
    }

    @Test("已有用户配置：增量注入、哈希备份、卸载保留用户内容")
    func mergePreservesUserConfiguration() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        let schema = environment.rime.appendingPathComponent("double_pinyin_flypy.schema.yaml")
        try Data("schema:\n  schema_id: double_pinyin_flypy\n".utf8).write(to: schema)

        let userContent = """
        # 用户自己的配置
        patch:
          "menu/page_size": 9
          "style/color_scheme": google

        """
        try Data(userContent.utf8).write(to: environment.custom)
        let originalHash = sha256(Data(userContent.utf8))

        let result = try environment.manager.install()
        let installed = try String(contentsOf: environment.custom, encoding: .utf8)
        #expect(installed.contains("# 用户自己的配置"))
        #expect(installed.contains("\"menu/page_size\": 9"))
        #expect(installed.contains("\"style/color_scheme\": google"))
        #expect(installed.contains("lua_processor@*heying_notifier"))

        let manifestData = try Data(contentsOf: result.backupDirectory.appendingPathComponent("manifest.json"))
        let manifest = try JSONDecoder().decode(RimeBackupManifest.self, from: manifestData)
        let customEntry = try #require(manifest.files.first { $0.originalPath == environment.custom.path })
        #expect(customEntry.existed)
        #expect(customEntry.sha256 == originalHash)
        let backupPath = try #require(customEntry.backupPath)
        let backupContents = try String(contentsOfFile: backupPath, encoding: .utf8)
        #expect(backupContents == userContent)

        // 安装后用户又自行新增一行，卸载时必须保留。
        let appended = installed + "  \"style/font_face\": \"PingFang SC\"\n"
        try Data(appended.utf8).write(to: environment.custom)

        _ = try environment.manager.uninstall()
        let remaining = try String(contentsOf: environment.custom, encoding: .utf8)
        #expect(remaining.contains("# 用户自己的配置"))
        #expect(remaining.contains("\"menu/page_size\": 9"))
        #expect(remaining.contains("\"style/font_face\": \"PingFang SC\""))
        #expect(!remaining.contains("heying_notifier"))
        #expect(!remaining.contains("[HeYing]"))
    }

    @Test("从 default.custom.yaml 识别当前双拼方案")
    func detectSchemaFromDefault() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        let defaultCustom = """
        patch:
          schema_list:
            - schema: double_pinyin_abc
            - schema: rime_ice

        """
        try Data(defaultCustom.utf8).write(to: environment.rime.appendingPathComponent("default.custom.yaml"))
        try Data("schema:\n  schema_id: double_pinyin_abc\n".utf8)
            .write(to: environment.rime.appendingPathComponent("double_pinyin_abc.schema.yaml"))

        #expect(environment.manager.detectSchemaID() == "double_pinyin_abc")
        let result = try environment.manager.install()
        #expect(result.schemaID == "double_pinyin_abc")
        #expect(result.configurationPath.lastPathComponent == "double_pinyin_abc.custom.yaml")
        #expect(FileManager.default.fileExists(atPath: result.configurationPath.path))
    }

    @Test("行内 patch 拒绝注入并提示")
    func inlinePatchRejected() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        try Data("patch: {menu/page_size: 9}\n".utf8).write(to: environment.custom)
        do {
            _ = try environment.manager.install()
            Issue.record("应当拒绝行内 patch")
        } catch let error as RimePluginError {
            guard case .unsupportedInlinePatch = error else {
                Issue.record("错误类型不符: \(error)")
                return
            }
        }
        #expect(!FileManager.default.fileExists(atPath: environment.paths.pluginFileURL.path))
    }

    @Test("配置文件无法解码时拒绝安装，绝不当作空文件覆盖")
    func unreadableConfigurationFailsClosed() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        let invalid = Data([0xFF, 0xFE, 0x00, 0x81, 0x40])
        try invalid.write(to: environment.custom)
        do {
            _ = try environment.manager.install()
            Issue.record("非 UTF-8 配置应拒绝安装")
        } catch let error as RimePluginError {
            guard case .configurationUnreadable = error else {
                Issue.record("错误类型不符: \(error)")
                return
            }
        }
        #expect(try Data(contentsOf: environment.custom) == invalid)
        #expect(!FileManager.default.fileExists(atPath: environment.paths.pluginFileURL.path))
    }

    @Test("备份失败时中止安装且原配置保持不变")
    func backupFailureAbortsInstall() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        let original = "patch:\n  \"menu/page_size\": 7\n"
        try Data(original.utf8).write(to: environment.custom)
        let backups = environment.paths.backupsDirectory
        try FileManager.default.createDirectory(
            at: backups.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data("not a directory".utf8).write(to: backups)

        do {
            _ = try environment.manager.install()
            Issue.record("备份目录不可用时应中止安装")
        } catch let error as RimePluginError {
            guard case .backupFailed = error else {
                Issue.record("错误类型不符: \(error)")
                return
            }
        }
        #expect(try String(contentsOf: environment.custom, encoding: .utf8) == original)
        #expect(!FileManager.default.fileExists(atPath: environment.paths.pluginFileURL.path))
    }

    @Test("安装清单记录哈希，卸载后移除")
    func installManifestLifecycle() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        let result = try environment.manager.install()
        let manifest = try #require(environment.manager.installedManifest())
        #expect(manifest.schemaID == "double_pinyin_flypy")
        #expect(manifest.configurationPath == result.configurationPath.path)
        let pluginData = try Data(contentsOf: environment.paths.pluginFileURL)
        #expect(manifest.pluginSHA256 == sha256(pluginData))
        let configData = try Data(contentsOf: result.configurationPath)
        #expect(manifest.configurationSHA256 == sha256(configData))

        _ = try environment.manager.uninstall()
        #expect(environment.manager.installedManifest() == nil)
        #expect(!FileManager.default.fileExists(atPath: environment.manager.installedManifestURL.path))
    }

    @Test("插件安装后被修改时拒绝自动卸载")
    func uninstallRefusesModifiedPlugin() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        _ = try environment.manager.install()
        let installed = try Data(contentsOf: environment.paths.pluginFileURL)
        try Data("-- user edit\n".utf8).write(to: environment.paths.pluginFileURL)

        do {
            _ = try environment.manager.uninstall()
            Issue.record("插件被修改后不应自动删除")
        } catch let error as RimePluginError {
            guard case .installedFileModified = error else {
                Issue.record("错误类型不符: \(error)")
                return
            }
        }
        #expect(FileManager.default.fileExists(atPath: environment.paths.pluginFileURL.path))
        #expect(environment.manager.installedManifest() != nil)

        // 恢复原内容后可以正常卸载。
        try installed.write(to: environment.paths.pluginFileURL)
        _ = try environment.manager.uninstall()
        #expect(!FileManager.default.fileExists(atPath: environment.paths.pluginFileURL.path))
    }

    @Test("卸载只移除带标记的注入块，保留用户同名文本")
    func uninstallPreservesUserTextThatLooksLikeMarker() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        let userContent = """
        # 我的笔记：[HeYing] 处理器的说明
        patch:
          "menu/page_size": 9
          # lua_processor@*heying_notifier 是插件入口
        """
        try Data(userContent.utf8).write(to: environment.custom)
        _ = try environment.manager.install()

        let installed = try String(contentsOf: environment.custom, encoding: .utf8)
        #expect(installed.contains("lua_processor@*heying_notifier"))
        #expect(installed.contains("[HeYing] begin"))

        _ = try environment.manager.uninstall()
        let remaining = try String(contentsOf: environment.custom, encoding: .utf8)
        #expect(remaining.contains("# 我的笔记：[HeYing] 处理器的说明"))
        #expect(remaining.contains("\"menu/page_size\": 9"))
        #expect(remaining.contains("# lua_processor@*heying_notifier 是插件入口"))
        #expect(!remaining.contains("[HeYing] begin"))
        #expect(!remaining.contains("[HeYing] end"))
    }

    @Test("卸载按安装清单定位原方案配置，不因当前方案切换而漏删")
    func uninstallUsesManifestConfigurationPath() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        let originalSchema = environment.rime.appendingPathComponent("double_pinyin_abc.schema.yaml")
        try Data("schema:\n  schema_id: double_pinyin_abc\n".utf8).write(to: originalSchema)
        try Data("patch:\n  schema_list:\n    - schema: double_pinyin_abc\n".utf8)
            .write(to: environment.rime.appendingPathComponent("default.custom.yaml"))

        let result = try environment.manager.install()
        #expect(result.schemaID == "double_pinyin_abc")

        // 用户安装后切换默认方案。
        try Data("patch:\n  schema_list:\n    - schema: double_pinyin_flypy\n".utf8)
            .write(to: environment.rime.appendingPathComponent("default.custom.yaml"))
        _ = try environment.manager.uninstall()

        #expect(!FileManager.default.fileExists(atPath: result.configurationPath.path))
    }

    @Test("未安装鼠须管时拒绝安装")
    func missingSquirrel() throws {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("heying-rime-missing-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let paths = RimePaths(
            homeDirectory: home,
            rimeUserDirectory: home.appendingPathComponent("Library/Rime"),
            appSupportDirectory: home.appendingPathComponent("Library/Application Support/HeYing"),
            systemSquirrelPath: home.appendingPathComponent("NoSquirrel.app"),
            userSquirrelPath: home.appendingPathComponent("NoSquirrelUser.app")
        )
        let manager = RimePluginManager(
            paths: paths,
            pluginSourceURL: Self.packageRoot.appendingPathComponent("Resources/rime/heying_notifier.lua")
        )
        do {
            _ = try manager.install()
            Issue.record("未安装鼠须管时应抛错")
        } catch let error as RimePluginError {
            #expect(error == .squirrelNotInstalled)
        }
    }
}
