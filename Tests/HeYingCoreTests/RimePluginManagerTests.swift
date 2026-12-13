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
        // 首次安装时安装清单尚不存在，备份只覆盖 custom 与插件本体两个文件。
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

    @Test("user.yaml 的 previously_selected_schema 优先于 schema_list 顺序")
    func previouslySelectedSchemaWins() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        // schema_list 把 abc 放在第一位，但用户当前启用的是 flypy。
        try Data("patch:\n  schema_list:\n    - schema: double_pinyin_abc\n    - schema: double_pinyin_flypy\n".utf8)
            .write(to: environment.rime.appendingPathComponent("default.custom.yaml"))
        try Data("var:\n  previously_selected_schema: double_pinyin_flypy\n".utf8)
            .write(to: environment.rime.appendingPathComponent("user.yaml"))

        #expect(environment.manager.detectSchemaID() == "double_pinyin_flypy")
        let result = try environment.manager.install()
        #expect(result.schemaID == "double_pinyin_flypy")
        #expect(result.configurationPath.lastPathComponent == "double_pinyin_flypy.custom.yaml")
    }

    @Test("多个双拼候选且无当前方案记录时拒绝猜测，提示用户确认")
    func ambiguousSchemaCandidatesRejectInstall() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        try Data("patch:\n  schema_list:\n    - schema: double_pinyin_abc\n    - schema: double_pinyin_flypy\n".utf8)
            .write(to: environment.rime.appendingPathComponent("default.custom.yaml"))

        let detection = environment.manager.detectSchema()
        #expect(detection == .ambiguous(["double_pinyin_abc", "double_pinyin_flypy"]))

        do {
            _ = try environment.manager.install()
            Issue.record("存在多个双拼候选时不应静默选择第一个")
        } catch let error as RimePluginError {
            guard case .schemaUndetermined(let candidates) = error else {
                Issue.record("错误类型不符: \(error)")
                return
            }
            #expect(candidates == ["double_pinyin_abc", "double_pinyin_flypy"])
        }
        // 不得向任何 custom 文件注入内容。
        #expect(!FileManager.default.fileExists(atPath: environment.custom.path))
        #expect(!FileManager.default.fileExists(
            atPath: environment.rime.appendingPathComponent("double_pinyin_abc.custom.yaml").path
        ))
        #expect(!FileManager.default.fileExists(atPath: environment.paths.pluginFileURL.path))
    }

    @Test("非双拼的当前方案不采信，回退列表中唯一双拼候选")
    func nonDoublePinyinSelectionFallsBackToUniqueCandidate() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        try Data("patch:\n  schema_list:\n    - schema: luna_pinyin\n    - schema: double_pinyin_abc\n".utf8)
            .write(to: environment.rime.appendingPathComponent("default.custom.yaml"))
        try Data("var:\n  previously_selected_schema: luna_pinyin\n".utf8)
            .write(to: environment.rime.appendingPathComponent("user.yaml"))
        try Data("schema:\n  schema_id: double_pinyin_abc\n".utf8)
            .write(to: environment.rime.appendingPathComponent("double_pinyin_abc.schema.yaml"))

        #expect(environment.manager.detectSchemaID() == "double_pinyin_abc")
        let result = try environment.manager.install()
        #expect(result.schemaID == "double_pinyin_abc")
    }

    @Test("保存方案不在有效 schema_list 中时不可采信，回退唯一双拼候选")
    func savedSchemaOutsideSchemaListIsNotTrusted() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        // librime Switcher::CreateSchema：保存记录不是列表成员时回退列表首项。
        // 列表里 abc 是唯一双拼候选，保存的 flypy 已被移出列表 → 采信 abc。
        try Data("patch:\n  schema_list:\n    - schema: rime_ice\n    - schema: double_pinyin_abc\n".utf8)
            .write(to: environment.rime.appendingPathComponent("default.custom.yaml"))
        try Data("var:\n  previously_selected_schema: double_pinyin_flypy\n".utf8)
            .write(to: environment.rime.appendingPathComponent("user.yaml"))

        #expect(environment.manager.detectSchema() == .unique("double_pinyin_abc"))
        let result = try environment.manager.install()
        #expect(result.schemaID == "double_pinyin_abc")
    }

    @Test("fix_schema_list_order 开启时保存记录被忽略（librime CreateSchema 语义）")
    func fixSchemaListOrderIgnoresSavedSelection() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        try Data(
            """
            patch:
              schema_list:
                - schema: double_pinyin_abc
                - schema: double_pinyin_flypy
              "switcher/fix_schema_list_order": true

            """
            .utf8
        ).write(to: environment.rime.appendingPathComponent("default.custom.yaml"))
        try Data("var:\n  previously_selected_schema: double_pinyin_flypy\n".utf8)
            .write(to: environment.rime.appendingPathComponent("user.yaml"))

        // 保存记录被忽略：多双拼候选无法唯一确认，拒绝猜测。
        #expect(environment.manager.detectSchema() == .ambiguous(["double_pinyin_abc", "double_pinyin_flypy"]))
        do {
            _ = try environment.manager.install()
            Issue.record("fix_schema_list_order 下多候选应拒绝猜测")
        } catch let error as RimePluginError {
            guard case .schemaUndetermined = error else {
                Issue.record("错误类型不符: \(error)")
                return
            }
        }

        // 列表只剩一个双拼候选时仍可采用。
        try Data(
            """
            patch:
              schema_list:
                - schema: rime_ice
                - schema: double_pinyin_flypy
              "switcher/fix_schema_list_order": true

            """
            .utf8
        ).write(to: environment.rime.appendingPathComponent("default.custom.yaml"))
        #expect(environment.manager.detectSchema() == .unique("double_pinyin_flypy"))
    }

    @Test("目录中碰巧存在的 .schema.yaml 不作为启用方案候选")
    func directorySchemaFileWithoutListIsNotCandidate() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        // 列表只有非双拼方案；目录里虽有 flypy 的 .schema.yaml 文件，
        // 但文件存在不代表方案被启用，不得据此认定。
        try Data("patch:\n  schema_list:\n    - schema: rime_ice\n".utf8)
            .write(to: environment.rime.appendingPathComponent("default.custom.yaml"))
        try Data("schema:\n  schema_id: double_pinyin_flypy\n".utf8)
            .write(to: environment.rime.appendingPathComponent("double_pinyin_flypy.schema.yaml"))

        #expect(environment.manager.detectSchema() == .unavailable)
    }

    @Test("卸载时删除插件失败：精确命中插件删除步骤，配置与清单保持不动")
    func uninstallSurfacesPluginRemovalFailure() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        _ = try environment.manager.install()
        let installedCustom = try String(contentsOf: environment.custom, encoding: .utf8)
        let installedManifest = environment.manager.installedManifest()

        // 只锁 lua 子目录（不是整个 Rime 根目录）：插件文件删除必然失败，
        // 而且故障确实命中「删除 lua/heying_notifier.lua」这一步。
        let luaDirectory = environment.paths.pluginFileURL.deletingLastPathComponent()
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: luaDirectory.path)
        do {
            _ = try environment.manager.uninstall()
            Issue.record("插件删除失败时不应返回成功")
        } catch let error as RimePluginError {
            guard case .pluginWriteFailed(let message) = error else {
                Issue.record("错误类型不符: \(error)")
                return
            }
            #expect(message.contains(environment.paths.pluginFileURL.path))
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: luaDirectory.path)

        // 插件仍在；custom 注入尚未被移除（失败发生在配置删除之前）；清单原样。
        #expect(FileManager.default.fileExists(atPath: environment.paths.pluginFileURL.path))
        #expect(try String(contentsOf: environment.custom, encoding: .utf8) == installedCustom)
        #expect(environment.manager.installedManifest() == installedManifest)

        // 权限恢复后可正常卸载。
        _ = try environment.manager.uninstall()
        #expect(!FileManager.default.fileExists(atPath: environment.paths.pluginFileURL.path))
    }

    @Test("清单路径是含预存文件的目录：fail-closed 拒绝安装，目录与内容完整保留")
    func manifestDirectoryFailsClosed() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        let userContent = "patch:\n  \"menu/page_size\": 9\n"
        try Data(userContent.utf8).write(to: environment.custom)
        // 清单路径被一个包含预存文件的目录占用：绝不把目录当成「不存在」，
        // 也绝不以「原本不存在」为由在回滚时递归删除它。
        let manifestDirectory = environment.manager.installedManifestURL
        try FileManager.default.createDirectory(at: manifestDirectory, withIntermediateDirectories: true)
        let preservedFile = manifestDirectory.appendingPathComponent("user-data.txt")
        try Data("预存内容".utf8).write(to: preservedFile)

        do {
            _ = try environment.manager.install()
            Issue.record("清单路径为目录时应 fail-closed 中止安装")
        } catch let error as RimePluginError {
            guard case .unsupportedPathState(let path, let kind) = error else {
                Issue.record("错误类型不符: \(error)")
                return
            }
            #expect(path == manifestDirectory.path)
            #expect(kind == "目录")
        }

        // 预存目录与内容原样保留；custom 与插件完全未被触碰。
        #expect(try String(contentsOf: preservedFile, encoding: .utf8) == "预存内容")
        #expect(try String(contentsOf: environment.custom, encoding: .utf8) == userContent)
        #expect(!FileManager.default.fileExists(atPath: environment.paths.pluginFileURL.path))
    }

    @Test("配置或清单路径为符号链接时 fail-closed，符号链接与其目标都不被改动")
    func symlinkedPathsFailClosed() throws {
        do {
            let environment = try makeEnvironment()
            defer { cleanup(environment) }
            let outside = environment.home.appendingPathComponent("outside-custom.yaml")
            try Data("patch:\n  \"menu/page_size\": 3\n".utf8).write(to: outside)
            try FileManager.default.createSymbolicLink(
                at: environment.custom,
                withDestinationURL: outside
            )
            do {
                _ = try environment.manager.install()
                Issue.record("配置为符号链接时应 fail-closed")
            } catch let error as RimePluginError {
                guard case .unsupportedPathState(let path, let kind) = error else {
                    Issue.record("错误类型不符: \(error)")
                    return
                }
                #expect(path == environment.custom.path)
                #expect(kind == "符号链接")
            }
            // 符号链接与目标文件均未被改动，也没有插件残留。
            #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: environment.custom.path)) != nil)
            #expect(try String(contentsOf: outside, encoding: .utf8).contains("menu/page_size"))
            #expect(!FileManager.default.fileExists(atPath: environment.paths.pluginFileURL.path))
        }

        do {
            let environment = try makeEnvironment()
            defer { cleanup(environment) }
            let outside = environment.home.appendingPathComponent("outside-manifest.json")
            try Data("{}".utf8).write(to: outside)
            try FileManager.default.createDirectory(
                at: environment.paths.appSupportDirectory,
                withIntermediateDirectories: true
            )
            try FileManager.default.createSymbolicLink(
                at: environment.manager.installedManifestURL,
                withDestinationURL: outside
            )
            do {
                _ = try environment.manager.install()
                Issue.record("清单为符号链接时应 fail-closed")
            } catch let error as RimePluginError {
                guard case .unsupportedPathState = error else {
                    Issue.record("错误类型不符: \(error)")
                    return
                }
            }
            #expect(try String(contentsOf: outside, encoding: .utf8) == "{}")
            #expect(!FileManager.default.fileExists(atPath: environment.paths.pluginFileURL.path))
        }
    }

    @Test("清单为不可读普通文件时 fail-closed，绝不当作不存在继续事务")
    func unreadableManifestFailsClosed() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        let userContent = "patch:\n  \"menu/page_size\": 9\n"
        try Data(userContent.utf8).write(to: environment.custom)
        let manifestURL = environment.manager.installedManifestURL
        try FileManager.default.createDirectory(
            at: environment.paths.appSupportDirectory,
            withIntermediateDirectories: true
        )
        try Data("{}".utf8).write(to: manifestURL)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: manifestURL.path)

        do {
            _ = try environment.manager.install()
            Issue.record("清单不可读时应 fail-closed")
        } catch let error as RimePluginError {
            guard case .manifestFailed = error else {
                Issue.record("错误类型不符: \(error)")
                return
            }
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: manifestURL.path)
        #expect(try String(contentsOf: manifestURL, encoding: .utf8) == "{}")
        #expect(try String(contentsOf: environment.custom, encoding: .utf8) == userContent)
        #expect(!FileManager.default.fileExists(atPath: environment.paths.pluginFileURL.path))
    }

    @Test("安装清单损坏：安装与卸载都拒绝执行，原文件保留")
    func corruptManifestFailsClosedForBothDirections() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        let userContent = "patch:\n  \"menu/page_size\": 9\n"
        try Data(userContent.utf8).write(to: environment.custom)
        let manifestURL = environment.manager.installedManifestURL
        try FileManager.default.createDirectory(
            at: environment.paths.appSupportDirectory,
            withIntermediateDirectories: true
        )
        try Data("this is not json".utf8).write(to: manifestURL)

        do {
            _ = try environment.manager.install()
            Issue.record("清单损坏时安装应中止")
        } catch let error as RimePluginError {
            guard case .manifestFailed = error else {
                Issue.record("错误类型不符: \(error)")
                return
            }
        }
        do {
            _ = try environment.manager.uninstall()
            Issue.record("清单损坏时卸载应中止：无法定位全部注入目标")
        } catch let error as RimePluginError {
            guard case .manifestFailed = error else {
                Issue.record("错误类型不符: \(error)")
                return
            }
        }

        #expect(try String(contentsOf: manifestURL, encoding: .utf8) == "this is not json")
        #expect(try String(contentsOf: environment.custom, encoding: .utf8) == userContent)
        #expect(!FileManager.default.fileExists(atPath: environment.paths.pluginFileURL.path))
    }

    @Test("方案切换后重装：旧方案注入被精确迁移，卸载后 A、B 均无残留")
    func schemaSwitchReinstallMigratesOldInjection() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        // A 方案（abc）安装，custom 里带用户内容。
        try Data("schema:\n  schema_id: double_pinyin_abc\n".utf8)
            .write(to: environment.rime.appendingPathComponent("double_pinyin_abc.schema.yaml"))
        let abcUserContent = "patch:\n  \"menu/page_size\": 6\n"
        try Data(abcUserContent.utf8).write(
            to: environment.rime.appendingPathComponent("double_pinyin_abc.custom.yaml")
        )
        try Data("patch:\n  schema_list:\n    - schema: double_pinyin_abc\n".utf8)
            .write(to: environment.rime.appendingPathComponent("default.custom.yaml"))
        _ = try environment.manager.install()
        let abcCustom = environment.rime.appendingPathComponent("double_pinyin_abc.custom.yaml")
        #expect(try String(contentsOf: abcCustom, encoding: .utf8).contains("lua_processor@*heying_notifier"))

        // 切到 B 方案（flypy）重装。
        try Data("patch:\n  schema_list:\n    - schema: double_pinyin_flypy\n".utf8)
            .write(to: environment.rime.appendingPathComponent("default.custom.yaml"))
        _ = try environment.manager.install()

        // 旧方案注入被撤销，用户内容保留；新方案注入完成。
        let abcAfter = try String(contentsOf: abcCustom, encoding: .utf8)
        #expect(!abcAfter.contains("heying_notifier"))
        #expect(!abcAfter.contains("[HeYing]"))
        #expect(abcAfter.contains("\"menu/page_size\": 6"))
        let flypyAfter = try String(contentsOf: environment.custom, encoding: .utf8)
        #expect(flypyAfter.contains("lua_processor@*heying_notifier"))

        // 清单只记录当前仍由鹤影维护的目标。
        let manifest = try #require(environment.manager.installedManifest())
        #expect(manifest.schemaID == "double_pinyin_flypy")
        let targets = try #require(manifest.configurationTargets)
        #expect(targets.count == 1)
        #expect(targets[0].path == environment.custom.path)

        // 最终卸载：A、B 均无鹤影注入残留，用户自定义内容保持。
        _ = try environment.manager.uninstall()
        let abcFinal = try String(contentsOf: abcCustom, encoding: .utf8)
        #expect(!abcFinal.contains("heying_notifier"))
        #expect(abcFinal.contains("\"menu/page_size\": 6"))
        #expect(!FileManager.default.fileExists(atPath: environment.custom.path))
        #expect(!FileManager.default.fileExists(atPath: environment.paths.pluginFileURL.path))
        #expect(environment.manager.installedManifest() == nil)
    }

    @Test("迁移目标状态异常：中止安装，旧方案注入与插件原样保留")
    func failedMigrationAbortsBeforeMutation() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        try Data("schema:\n  schema_id: double_pinyin_abc\n".utf8)
            .write(to: environment.rime.appendingPathComponent("double_pinyin_abc.schema.yaml"))
        try Data("patch:\n  \"menu/page_size\": 6\n".utf8).write(
            to: environment.rime.appendingPathComponent("double_pinyin_abc.custom.yaml")
        )
        try Data("patch:\n  schema_list:\n    - schema: double_pinyin_abc\n".utf8)
            .write(to: environment.rime.appendingPathComponent("default.custom.yaml"))
        _ = try environment.manager.install()
        let installedPlugin = try Data(contentsOf: environment.paths.pluginFileURL)
        let abcCustom = environment.rime.appendingPathComponent("double_pinyin_abc.custom.yaml")
        let abcBefore = try String(contentsOf: abcCustom, encoding: .utf8)

        // 新方案目标 custom 是符号链接：快照阶段 fail-closed，迁移与新注入都不发生。
        let outside = environment.home.appendingPathComponent("outside-flypy.yaml")
        try Data("outside".utf8).write(to: outside)
        try FileManager.default.createSymbolicLink(at: environment.custom, withDestinationURL: outside)
        try Data("patch:\n  schema_list:\n    - schema: double_pinyin_flypy\n".utf8)
            .write(to: environment.rime.appendingPathComponent("default.custom.yaml"))

        do {
            _ = try environment.manager.install()
            Issue.record("新目标为符号链接时应 fail-closed")
        } catch let error as RimePluginError {
            guard case .unsupportedPathState = error else {
                Issue.record("错误类型不符: \(error)")
                return
            }
        }

        #expect(try String(contentsOf: abcCustom, encoding: .utf8) == abcBefore)
        #expect(try Data(contentsOf: environment.paths.pluginFileURL) == installedPlugin)
        #expect(try String(contentsOf: outside, encoding: .utf8) == "outside")
    }

    @Test("清单含重复路径目标：迁移按路径去重，安装成功且文件只处理一次")
    func duplicateManifestTargetsAreDeduplicatedDuringMigration() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        try Data("schema:\n  schema_id: double_pinyin_abc\n".utf8)
            .write(to: environment.rime.appendingPathComponent("double_pinyin_abc.schema.yaml"))
        try Data("patch:\n  \"menu/page_size\": 6\n".utf8).write(
            to: environment.rime.appendingPathComponent("double_pinyin_abc.custom.yaml")
        )
        try Data("patch:\n  schema_list:\n    - schema: double_pinyin_abc\n".utf8)
            .write(to: environment.rime.appendingPathComponent("default.custom.yaml"))
        _ = try environment.manager.install()

        // 手工构造含重复路径条目的清单（外部工具 / 手工编辑才可能产生）。
        let manifest = try #require(environment.manager.installedManifest())
        let target = try #require(manifest.configurationTargets?.first)
        let duplicated = RimeInstalledManifest(
            schemaID: manifest.schemaID,
            installedAt: manifest.installedAt,
            pluginPath: manifest.pluginPath,
            pluginSHA256: manifest.pluginSHA256,
            configurationPath: manifest.configurationPath,
            configurationSHA256: manifest.configurationSHA256,
            configurationExistedBefore: manifest.configurationExistedBefore,
            configurationTargets: [target, target]
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(duplicated).write(to: environment.manager.installedManifestURL)

        // 切换方案重装：迁移不得因重复路径对同一文件操作两次而失败。
        try Data("patch:\n  schema_list:\n    - schema: double_pinyin_flypy\n".utf8)
            .write(to: environment.rime.appendingPathComponent("default.custom.yaml"))
        _ = try environment.manager.install()

        let abcAfter = try String(
            contentsOf: environment.rime.appendingPathComponent("double_pinyin_abc.custom.yaml"),
            encoding: .utf8
        )
        #expect(!abcAfter.contains("heying_notifier"))
        #expect(abcAfter.contains("\"menu/page_size\": 6"))
        let result = try #require(environment.manager.installedManifest())
        #expect(result.schemaID == "double_pinyin_flypy")
    }

    @Test("迁移不删除从未含注入的预存旧目标文件（如只剩裸 patch:）")
    func migrationPreservesPreexistingFileWithoutInjection() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        try Data("schema:\n  schema_id: double_pinyin_abc\n".utf8)
            .write(to: environment.rime.appendingPathComponent("double_pinyin_abc.schema.yaml"))
        let abcUserContent = "patch:\n  \"menu/page_size\": 6\n"
        try Data(abcUserContent.utf8).write(
            to: environment.rime.appendingPathComponent("double_pinyin_abc.custom.yaml")
        )
        try Data("patch:\n  schema_list:\n    - schema: double_pinyin_abc\n".utf8)
            .write(to: environment.rime.appendingPathComponent("default.custom.yaml"))
        _ = try environment.manager.install()

        // 用户后来手动移除了注入条目，文件只剩裸 patch:（合法 YAML、无鹤影内容），
        // 但清单仍把它记录为旧目标。
        let abcCustom = environment.rime.appendingPathComponent("double_pinyin_abc.custom.yaml")
        try Data("patch:\n".utf8).write(to: abcCustom)
        let manifest = try #require(environment.manager.installedManifest())

        // 切换方案重装：迁移不得把预存文件当作「清理后为空」删除。
        try Data("patch:\n  schema_list:\n    - schema: double_pinyin_flypy\n".utf8)
            .write(to: environment.rime.appendingPathComponent("default.custom.yaml"))
        _ = try environment.manager.install()

        #expect(FileManager.default.fileExists(atPath: abcCustom.path))
        #expect(try String(contentsOf: abcCustom, encoding: .utf8) == "patch:\n")
        let result = try #require(environment.manager.installedManifest())
        #expect(result.schemaID == "double_pinyin_flypy")
        #expect(manifest.schemaID == "double_pinyin_abc")
    }

    @Test("卸载不删除从未含注入的预存目标文件")
    func uninstallPreservesPreexistingFileWithoutInjection() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        let userContent = "patch:\n  \"menu/page_size\": 9\n"
        try Data(userContent.utf8).write(to: environment.custom)
        _ = try environment.manager.install()

        // 用户手动移除了注入条目，文件只剩裸 patch:。
        try Data("patch:\n".utf8).write(to: environment.custom)

        _ = try environment.manager.uninstall()
        #expect(FileManager.default.fileExists(atPath: environment.custom.path))
        #expect(try String(contentsOf: environment.custom, encoding: .utf8) == "patch:\n")
        #expect(!FileManager.default.fileExists(atPath: environment.paths.pluginFileURL.path))
    }

    @Test("旧格式单目标清单兼容：卸载按记录路径精确清理")
    func legacyManifestFormatUninstall() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        let userContent = "patch:\n  \"menu/page_size\": 9\n"
        try Data(userContent.utf8).write(to: environment.custom)
        _ = try environment.manager.install()

        // 手工把清单降级为旧格式（去掉 configurationTargets 字段）。
        let manifest = try #require(environment.manager.installedManifest())
        let legacyJSON = """
        {
          "schemaID": "\(manifest.schemaID)",
          "installedAt": "\(manifest.installedAt)",
          "pluginPath": "\(manifest.pluginPath)",
          "pluginSHA256": "\(manifest.pluginSHA256)",
          "configurationPath": "\(manifest.configurationPath)",
          "configurationSHA256": "\(manifest.configurationSHA256)",
          "configurationExistedBefore": \(manifest.configurationExistedBefore)
        }
        """
        try Data(legacyJSON.utf8).write(to: environment.manager.installedManifestURL)
        #expect(environment.manager.installedManifest()?.configurationTargets == nil)

        _ = try environment.manager.uninstall()
        let remaining = try String(contentsOf: environment.custom, encoding: .utf8)
        #expect(remaining.contains("\"menu/page_size\": 9"))
        #expect(!remaining.contains("heying_notifier"))
        #expect(!FileManager.default.fileExists(atPath: environment.paths.pluginFileURL.path))
        #expect(!FileManager.default.fileExists(atPath: environment.manager.installedManifestURL.path))
    }

    @Test("写安装清单失败：整体回滚，预存清单文件内容原样保留")
    func manifestWriteFailureRollsBackInstall() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        let userContent = "patch:\n  \"menu/page_size\": 9\n"
        try Data(userContent.utf8).write(to: environment.custom)
        // 第一次安装建立基线（备份目录与安装清单）。
        _ = try environment.manager.install()
        let manifestURL = environment.manager.installedManifestURL
        let manifestBefore = try Data(contentsOf: manifestURL)
        let installedCustom = try String(contentsOf: environment.custom, encoding: .utf8)
        let installedPlugin = try Data(contentsOf: environment.paths.pluginFileURL)

        // Application Support 只读：备份可写（rime-backups 已存在），
        // 插件复制与注入成功，最后写清单一步必然失败，真正走到回滚路径。
        let appSupport = environment.paths.appSupportDirectory
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: appSupport.path)
        do {
            _ = try environment.manager.install()
            Issue.record("清单写入失败时应中止安装")
        } catch let error as RimePluginError {
            guard case .manifestFailed = error else {
                Issue.record("错误类型不符: \(error)")
                return
            }
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: appSupport.path)

        // 回滚：插件恢复原内容，custom 保持注入内容不变，预存清单文件逐字节保留。
        #expect(try Data(contentsOf: environment.paths.pluginFileURL) == installedPlugin)
        #expect(try String(contentsOf: environment.custom, encoding: .utf8) == installedCustom)
        #expect(try Data(contentsOf: manifestURL) == manifestBefore)
    }

    @Test("复制插件失败：中止安装且用户配置保持原样")
    func pluginCopyFailureAbortsInstall() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        let userContent = "patch:\n  \"menu/page_size\": 7\n"
        try Data(userContent.utf8).write(to: environment.custom)

        // lua 目录预放只读目录，使插件复制必然失败。
        let luaDirectory = environment.paths.pluginFileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: luaDirectory, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: luaDirectory.path)

        do {
            _ = try environment.manager.install()
            Issue.record("插件复制失败时应中止安装")
        } catch let error as RimePluginError {
            guard case .pluginWriteFailed = error else {
                Issue.record("错误类型不符: \(error)")
                return
            }
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: luaDirectory.path)

        #expect(!FileManager.default.fileExists(atPath: environment.paths.pluginFileURL.path))
        // custom 完全未被触碰，也没有留下安装清单。
        #expect(try String(contentsOf: environment.custom, encoding: .utf8) == userContent)
        #expect(!FileManager.default.fileExists(atPath: environment.manager.installedManifestURL.path))
    }

    @Test("卸载时移除清单失败：回滚插件与配置，不留下半卸载状态")
    func uninstallManifestRemovalFailureRollsBack() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        try Data("patch:\n  \"menu/page_size\": 9\n".utf8).write(to: environment.custom)
        _ = try environment.manager.install()
        let installedCustom = try String(contentsOf: environment.custom, encoding: .utf8)
        let installedManifest = environment.manager.installedManifest()
        let installedPlugin = try Data(contentsOf: environment.paths.pluginFileURL)

        // Application Support 目录只读：移除安装清单必然失败（是卸载的最后一步）。
        let appSupport = environment.paths.appSupportDirectory
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: appSupport.path)
        do {
            _ = try environment.manager.uninstall()
            Issue.record("清单移除失败时不应返回成功")
        } catch let error as RimePluginError {
            guard case .manifestFailed = error else {
                Issue.record("错误类型不符: \(error)")
                return
            }
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: appSupport.path)

        // 回滚：插件恢复原内容，custom 仍是注入后的内容，清单原样保留。
        #expect(try Data(contentsOf: environment.paths.pluginFileURL) == installedPlugin)
        #expect(try String(contentsOf: environment.custom, encoding: .utf8) == installedCustom)
        #expect(environment.manager.installedManifest() == installedManifest)

        // 目录权限恢复后可正常卸载。
        _ = try environment.manager.uninstall()
        #expect(!FileManager.default.fileExists(atPath: environment.paths.pluginFileURL.path))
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
