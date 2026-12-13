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

    /// 鼠须管 App 内 librime 共享数据的位置。旧版在 `Contents/SharedSupport/rime-data`，
    /// 新版直接在 `Contents/SharedSupport` 下。
    private enum SquirrelDataLayout {
        case legacy
        case flat
    }

    private static let bundledSchemaList = "schema_list:\n  - schema: double_pinyin_flypy\n"

    private func makeEnvironment(
        systemSquirrel: Bool = true,
        userSquirrel: Bool = false,
        layout: SquirrelDataLayout = .legacy,
        userSquirrelDefaultYAML: String = bundledSchemaList
    ) throws -> Environment {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("heying-rime-\(UUID().uuidString)", isDirectory: true)
        let rime = home.appendingPathComponent("Library/Rime", isDirectory: true)
        let system = home.appendingPathComponent("Squirrel.app", isDirectory: true)
        let user = home.appendingPathComponent("Library/Input Methods/Squirrel.app", isDirectory: true)
        try FileManager.default.createDirectory(at: rime, withIntermediateDirectories: true)

        // 鼠须管自带数据包里的 default.yaml：默认只有小鹤双拼一个方案。
        // 需要其他方案列表的测试自行写 default.custom.yaml 或覆盖该文件。
        if systemSquirrel {
            try writeSquirrelDefault(to: system, layout: layout)
        }
        if userSquirrel {
            try writeSquirrelDefault(to: user, layout: layout, defaultYAML: userSquirrelDefaultYAML)
        }

        let paths = RimePaths(
            homeDirectory: home,
            rimeUserDirectory: rime,
            appSupportDirectory: home.appendingPathComponent("Library/Application Support/HeYing", isDirectory: true),
            systemSquirrelPath: systemSquirrel ? system : home.appendingPathComponent("NoSystemSquirrel.app"),
            userSquirrelPath: userSquirrel ? user : home.appendingPathComponent("NoUserSquirrel.app")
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

    private func writeSquirrelDefault(
        to squirrel: URL,
        layout: SquirrelDataLayout,
        defaultYAML: String = bundledSchemaList
    ) throws {
        let support = squirrel.appendingPathComponent("Contents/SharedSupport", isDirectory: true)
        let data = layout == .flat ? support : support.appendingPathComponent("rime-data", isDirectory: true)
        try FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
        try Data(defaultYAML.utf8).write(to: data.appendingPathComponent("default.yaml"), options: .atomic)
    }

    private func cleanup(_ environment: Environment) {
        try? FileManager.default.removeItem(at: environment.home)
    }

    private func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - 方案识别夹具

    private func write(_ text: String, to url: URL) throws {
        try Data(text.utf8).write(to: url, options: .atomic)
    }

    private func systemDefault(_ environment: Environment) -> URL {
        environment.paths.systemSquirrelPath.appendingPathComponent("Contents/SharedSupport/rime-data/default.yaml")
    }

    private func userDefault(_ environment: Environment) -> URL {
        environment.rime.appendingPathComponent("default.yaml")
    }

    private func defaultCustom(_ environment: Environment) -> URL {
        environment.rime.appendingPathComponent("default.custom.yaml")
    }

    private func userYAML(_ environment: Environment) -> URL {
        environment.rime.appendingPathComponent("user.yaml")
    }

    private func expectNothingWritten(_ environment: Environment) {
        #expect(!FileManager.default.fileExists(atPath: environment.paths.pluginFileURL.path))
        #expect(environment.manager.installedManifest() == nil)
        #expect(!FileManager.default.fileExists(atPath: environment.paths.backupsDirectory.path))
    }

    /// 临时 home 下整棵目录树：相对路径 → 类别或内容摘要。用于断言「什么都没被改动」。
    private func treeState(_ environment: Environment) -> [String: String] {
        let base = environment.home.standardizedFileURL.path
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey]
        guard let enumerator = FileManager.default.enumerator(
            at: environment.home, includingPropertiesForKeys: Array(keys)
        ) else { return [:] }
        var state: [String: String] = [:]
        for case let url as URL in enumerator {
            let path = String(url.standardizedFileURL.path.dropFirst(base.count))
            let values = try? url.resourceValues(forKeys: keys)
            if values?.isSymbolicLink == true {
                state[path] = "link"
            } else if values?.isDirectory == true {
                state[path] = "dir"
            } else if values?.isRegularFile == true, let data = try? Data(contentsOf: url) {
                state[path] = "file:" + sha256(data)
            } else {
                state[path] = "other"
            }
        }
        return state
    }

    /// 拒绝安装意味着一个字节都不动：目录树（含测试预置的配置文件）前后完全一致。
    private func expectInstallRefused(_ environment: Environment, _ expected: RimePluginError) {
        let before = treeState(environment)
        do {
            _ = try environment.manager.install()
            Issue.record("应当拒绝安装：\(expected)")
        } catch let error as RimePluginError {
            #expect(error == expected)
        } catch {
            Issue.record("错误类型不符: \(error)")
        }
        #expect(treeState(environment) == before)
    }

    @Test("连接状态：未装鼠须管 / 未装插件 / 已安装待连接 / 已连接")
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

        #expect(environment.manager.detectSchema() == .unique("double_pinyin_abc"))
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

        #expect(environment.manager.detectSchema() == .confirmed("double_pinyin_flypy"))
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

    @Test("保存记录有效但指向非双拼方案：拒绝安装，不静默改选列表里的双拼候选")
    func savedNonDoublePinyinSchemaRefusesInstall() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        // 用户当前启用的是全拼；列表里虽有一个双拼方案，但它不是正在使用的方案。
        try Data("patch:\n  schema_list:\n    - schema: luna_pinyin\n    - schema: double_pinyin_abc\n".utf8)
            .write(to: environment.rime.appendingPathComponent("default.custom.yaml"))
        try Data("var:\n  previously_selected_schema: luna_pinyin\n".utf8)
            .write(to: environment.rime.appendingPathComponent("user.yaml"))
        try Data("schema:\n  schema_id: double_pinyin_abc\n".utf8)
            .write(to: environment.rime.appendingPathComponent("double_pinyin_abc.schema.yaml"))

        #expect(environment.manager.detectSchema() == .notDoublePinyin("luna_pinyin"))
        expectInstallRefused(environment, .schemaNotDoublePinyin("luna_pinyin"))
        expectNothingWritten(environment)
    }

    @Test("保存记录不在有效 schema_list 中：按 librime 回退列表首项，首项非双拼则拒绝")
    func savedSchemaOutsideSchemaListFallsBackToFirstEntry() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        // librime Switcher::CreateSchema：保存记录不是列表成员时回退列表首项 rime_ice。
        // 列表里的 abc 虽是唯一双拼候选，但不是引擎会加载的方案，不得据此写入。
        try Data("patch:\n  schema_list:\n    - schema: rime_ice\n    - schema: double_pinyin_abc\n".utf8)
            .write(to: environment.rime.appendingPathComponent("default.custom.yaml"))
        try Data("var:\n  previously_selected_schema: double_pinyin_flypy\n".utf8)
            .write(to: environment.rime.appendingPathComponent("user.yaml"))

        #expect(environment.manager.detectSchema() == .notDoublePinyin("rime_ice"))
        expectInstallRefused(environment, .schemaNotDoublePinyin("rime_ice"))
        expectNothingWritten(environment)
    }

    @Test("列表只有一个双拼候选但它不是启动方案：不等于正在使用它")
    func singleDoublePinyinCandidateIsNotInUseWhenFirstEntryDiffers() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        try Data("patch:\n  schema_list:\n    - schema: rime_ice\n    - schema: double_pinyin_flypy\n".utf8)
            .write(to: environment.rime.appendingPathComponent("default.custom.yaml"))

        #expect(environment.manager.detectSchema() == .notDoublePinyin("rime_ice"))
        expectInstallRefused(environment, .schemaNotDoublePinyin("rime_ice"))
        expectNothingWritten(environment)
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

        // 开关开启时引擎固定从列表首项启动：首项是双拼且是唯一候选时可以采用。
        try Data(
            """
            patch:
              schema_list:
                - schema: double_pinyin_flypy
                - schema: rime_ice
              "switcher/fix_schema_list_order": true

            """
            .utf8
        ).write(to: environment.rime.appendingPathComponent("default.custom.yaml"))
        #expect(environment.manager.detectSchema() == .unique("double_pinyin_flypy"))

        // 双拼候选不在首项：引擎启动的是 rime_ice，保存的双拼记录不再生效。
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
        #expect(environment.manager.detectSchema() == .notDoublePinyin("rime_ice"))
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

        #expect(environment.manager.detectSchema() == .notDoublePinyin("rime_ice"))
        expectInstallRefused(environment, .schemaNotDoublePinyin("rime_ice"))
        expectNothingWritten(environment)
    }

    // MARK: - YAML 标量、行尾注释与配置覆盖（librime 配置分层语义）

    @Test("schema_list 条目的行尾注释与引号：按标量解析，不把注释拼进文件名")
    func schemaListEntriesAreParsedAsScalars() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        try write(
            """
            patch:
              schema_list:
                - schema: rime_ice # current schema
                - schema: "double_pinyin_flypy"
                - schema: 'luna_pinyin'

            """,
            to: defaultCustom(environment)
        )
        // 保存记录指向第二个条目。行尾注释若被拼进方案 ID，记录就对不上而回退到首项。
        try write("var:\n  previously_selected_schema: double_pinyin_flypy # current\n", to: userYAML(environment))

        #expect(environment.manager.detectSchema() == .confirmed("double_pinyin_flypy"))
        let result = try environment.manager.install()
        #expect(result.schemaID == "double_pinyin_flypy")
        #expect(result.configurationPath.lastPathComponent == "double_pinyin_flypy.custom.yaml")
        #expect(!FileManager.default.fileExists(
            atPath: environment.rime.appendingPathComponent("double_pinyin_flypy # current.custom.yaml").path
        ))
    }

    @Test("schema_list 条目的制表符行尾注释：同样按标量解析，不把注释拼进方案 ID")
    func tabSeparatedInlineCommentIsTreatedAsComment() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        // 编辑器粘贴常把行尾注释前的空格写成制表符；YAML 规范中 # 前任意空白
        // 都开始注释。若不识别，注释会被拼进方案 ID 并写出错误的 .custom.yaml 文件名。
        try write(
            "patch:\n  schema_list:\n    - schema: double_pinyin_flypy\t# tab 后的注释\n",
            to: defaultCustom(environment)
        )
        try write("var:\n  previously_selected_schema: double_pinyin_flypy\n", to: userYAML(environment))

        #expect(environment.manager.detectSchema() == .confirmed("double_pinyin_flypy"))
        let result = try environment.manager.install()
        #expect(result.configurationPath.lastPathComponent == "double_pinyin_flypy.custom.yaml")
        #expect(!FileManager.default.fileExists(
            atPath: environment.rime.appendingPathComponent("double_pinyin_flypy\t# tab 后的注释.custom.yaml").path
        ))
    }

    @Test("patch 键的前导斜杠：按 librime SplitPath 语义归一化，不静默忽略")
    func leadingSlashPatchKeysAreNormalizedLikeLibrime() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        // librime ConfigData::SplitPath 去掉键的全部前导斜杠："/schema_list"
        // 与 "schema_list" 对引擎完全等效；忽略它们会让有效配置判定与引擎分歧。
        try write(
            "schema_list:\n  - schema: double_pinyin_flypy\n  - schema: double_pinyin_mspy\n",
            to: systemDefault(environment)
        )
        try write(
            "patch:\n  /schema_list:\n    - schema: double_pinyin_mspy\n",
            to: defaultCustom(environment)
        )
        // 保存记录指向 flypy：归一化后有效列表只剩 mspy，记录必须被忽略，
        // 唯一候选 mspy 以 .unique 采信。
        try write("var:\n  previously_selected_schema: double_pinyin_flypy\n", to: userYAML(environment))

        #expect(environment.manager.detectSchema() == .unique("double_pinyin_mspy"))
        let result = try environment.manager.install()
        #expect(result.configurationPath.lastPathComponent == "double_pinyin_mspy.custom.yaml")
    }

    @Test("父目录链为符号链接时写入前拒绝，不穿透写入链接目标")
    func symlinkedParentDirectoryIsRefused() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        // lua 目录本身是符号链接：最终路径的 lstat 校验会被穿透写入绕过，
        // 必须在创建 / 复制前拒绝。
        let outside = environment.home.appendingPathComponent("outside-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        let luaDir = environment.rime.appendingPathComponent("lua", isDirectory: true)
        try FileManager.default.createSymbolicLink(at: luaDir, withDestinationURL: outside)

        expectInstallRefused(environment, .unsupportedPathState(luaDir.path, "符号链接"))
        let leaked = (try? FileManager.default.contentsOfDirectory(at: outside, includingPropertiesForKeys: nil))?
            .isEmpty == true
        #expect(leaked, "符号链接目标目录不得被写入")
    }

    @Test("生成头精确匹配：用户只共享前缀的注释行不被卸载误删")
    func removeProcessorKeepsUserLinesSharingMarkerPrefix() {
        let content = """
        # [HeYing] generated file — 由鹤影安装；卸载插件时会安全移除注入条目。

        patch:
          # [HeYing] begin
          "engine/processors/@before 0": lua_processor@*heying_notifier
          # [HeYing] end
          menu/page_size: 7

        # [HeYing] generated files are junk — 用户自己写的行
        """
        let result = RimeYAMLPatch.removeProcessor(from: content)
        #expect(result.content.contains("# [HeYing] generated files are junk"), "与生成头只共享前缀的用户行必须保留")
        #expect(!result.content.contains("由鹤影安装"), "鹤影生成的文件头仍应移除")
        #expect(!result.content.contains("heying_notifier"), "注入条目仍应移除")
        #expect(result.content.contains("menu/page_size: 7"), "用户原有配置保留")
    }

    @Test("default.custom.yaml 的 fix_schema_list_order=false 覆盖底层 default.yaml 的 true")
    func customPatchFixSchemaListOrderFalseOverridesLowerLayer() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        try write(
            """
            schema_list:
              - schema: double_pinyin_abc
              - schema: double_pinyin_flypy
            switcher:
              fix_schema_list_order: true

            """,
            to: systemDefault(environment)
        )
        try write("patch:\n  \"switcher/fix_schema_list_order\": false\n", to: defaultCustom(environment))
        try write("var:\n  previously_selected_schema: double_pinyin_flypy\n", to: userYAML(environment))

        // 高优先级 patch 覆盖后开关为 false：保存记录重新生效。
        #expect(environment.manager.detectSchema() == .confirmed("double_pinyin_flypy"))
        #expect(try environment.manager.install().schemaID == "double_pinyin_flypy")
    }

    @Test("default.custom.yaml 的 fix_schema_list_order=true 覆盖底层 default.yaml 的 false")
    func customPatchFixSchemaListOrderTrueOverridesLowerLayer() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        try write(
            """
            schema_list:
              - schema: double_pinyin_abc
              - schema: double_pinyin_flypy
            switcher:
              fix_schema_list_order: false

            """,
            to: systemDefault(environment)
        )
        try write("patch:\n  \"switcher/fix_schema_list_order\": true # 保持列表顺序\n", to: defaultCustom(environment))
        try write("var:\n  previously_selected_schema: double_pinyin_flypy\n", to: userYAML(environment))

        // 开关生效为 true：保存记录被引擎忽略，多候选拒绝猜测。
        #expect(environment.manager.detectSchema() == .ambiguous(["double_pinyin_abc", "double_pinyin_flypy"]))
        expectInstallRefused(environment, .schemaUndetermined(["double_pinyin_abc", "double_pinyin_flypy"]))
        expectNothingWritten(environment)
    }

    @Test("用户 default.yaml 整体遮蔽系统 default.yaml：未写 fix_schema_list_order 即为 false")
    func userDefaultYamlShadowsSystemFileAsAWhole() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        try write(
            """
            schema_list:
              - schema: double_pinyin_abc
              - schema: double_pinyin_flypy
            switcher:
              fix_schema_list_order: true

            """,
            to: systemDefault(environment)
        )
        // 用户目录的 default.yaml 按文件整体遮蔽系统同名文件，而不是逐键合并。
        try write(
            """
            schema_list:
              - schema: double_pinyin_abc
              - schema: double_pinyin_flypy

            """,
            to: userDefault(environment)
        )
        try write("var:\n  previously_selected_schema: double_pinyin_flypy\n", to: userYAML(environment))

        #expect(environment.manager.detectSchema() == .confirmed("double_pinyin_flypy"))
    }

    @Test("用户 default.yaml 未写 schema_list 时系统列表同样不再生效")
    func userDefaultYamlWithoutSchemaListShadowsSystemList() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        try write("switcher:\n  fix_schema_list_order: false\n\nother_key: 1\n", to: userDefault(environment))
        try write("var:\n  previously_selected_schema: double_pinyin_flypy\n", to: userYAML(environment))

        // 有效列表为空：读不到任何启用方案，拒绝安装而不是回退到猜测路径。
        #expect(environment.manager.detectSchema() == .unavailable)
        expectInstallRefused(environment, .schemaUnverifiable(
            "读不到有效的 schema_list（鼠须管数据目录中没有 default.yaml，或列表为空）"
        ))
        expectNothingWritten(environment)
    }

    @Test("user.yaml 的 previously_selected_schema：行尾注释与引号同样按标量解析")
    func previouslySelectedSchemaIsParsedAsScalar() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        try write(
            "patch:\n  schema_list:\n    - schema: double_pinyin_abc\n    - schema: double_pinyin_flypy\n",
            to: defaultCustom(environment)
        )
        // librime 在同一个 var 节点下还写入 schema_access_time 等嵌套映射。
        try write(
            """
            var:
              previously_selected_schema: double_pinyin_flypy # current
              schema_access_time:
                double_pinyin_abc: 1700000000

            """,
            to: userYAML(environment)
        )
        #expect(environment.manager.detectSchema() == .confirmed("double_pinyin_flypy"))
        #expect(try environment.manager.install().schemaID == "double_pinyin_flypy")

        _ = try environment.manager.uninstall()
        try write("var:\n  previously_selected_schema: \"double_pinyin_abc\"\n", to: userYAML(environment))
        #expect(environment.manager.detectSchema() == .confirmed("double_pinyin_abc"))
    }

    @Test("schema_list 单槽位 patch 与底层列表合并后再判定启动方案")
    func schemaListInsertPatchKeepsBaseEntries() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        try write(
            "schema_list:\n  - schema: double_pinyin_abc\n  - schema: rime_ice\n",
            to: systemDefault(environment)
        )
        // 只在列表前面插入一个条目（librime：值节点写入单个槽位）：
        // 有效列表是 [flypy, abc, rime_ice]，而不是只剩 flypy。
        try write(
            """
            patch:
              schema_list/@before 0:
                schema: double_pinyin_flypy

            """,
            to: defaultCustom(environment)
        )
        // 保存记录指向仍在有效列表里的 rime_ice：引擎启动的是它，不是被插到首位的 flypy。
        try write("var:\n  previously_selected_schema: rime_ice\n", to: userYAML(environment))

        #expect(environment.manager.detectSchema() == .notDoublePinyin("rime_ice"))
        expectInstallRefused(environment, .schemaNotDoublePinyin("rime_ice"))
        expectNothingWritten(environment)

        // 保存记录指向底层列表里的双拼方案 abc：它仍在有效列表中，可以采信。
        try write("var:\n  previously_selected_schema: double_pinyin_abc\n", to: userYAML(environment))
        #expect(environment.manager.detectSchema() == .confirmed("double_pinyin_abc"))
    }

    @Test("schema_list 列表值配单槽位 patch 键：效果无法确认，拒绝安装")
    func schemaListNestedListPatchIsUnverifiable() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        // 按 librime ConfigList::SetAt，列表值会原样写进一个槽位形成嵌套列表，
        // Switcher 遍历时会跳过它——不能把它当成「新增了一个方案」。
        try write(
            """
            patch:
              schema_list/@next 0:
                - schema: double_pinyin_flypy

            """,
            to: defaultCustom(environment)
        )

        let detection = environment.manager.detectSchema()
        guard case .unverifiable = detection else {
            Issue.record("列表值配单槽位 patch 键应判为无法确认，实际: \(detection)")
            return
        }
        let before = treeState(environment)
        do {
            _ = try environment.manager.install()
            Issue.record("效果无法确认的 patch 不应安装")
        } catch let error as RimePluginError {
            guard case .schemaUnverifiable = error else {
                Issue.record("错误类型不符: \(error)")
                return
            }
        }
        expectNothingWritten(environment)
        #expect(treeState(environment) == before)
    }

    @Test("schema_list 追加式 patch（/+）同样并入有效列表")
    func schemaListAppendPatchKeepsBaseEntries() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        try write("schema_list:\n  - schema: double_pinyin_flypy\n", to: systemDefault(environment))
        try write(
            """
            patch:
              schema_list/+:
                - schema: double_pinyin_abc

            """,
            to: defaultCustom(environment)
        )
        // 底层列表只有一个双拼候选，但追加后出现了第二个：无保存记录时不再唯一。
        #expect(environment.manager.detectSchema() == .ambiguous(["double_pinyin_flypy", "double_pinyin_abc"]))
    }

    @Test("schema_list 首项带 case 条件且无可采信记录：无法确认启动方案，拒绝安装")
    func conditionalFirstEntryWithoutRecordIsUnverifiable() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        try write(
            """
            patch:
              schema_list:
                - case: [mode/flypy]
                  schema: double_pinyin_flypy
                - schema: double_pinyin_abc

            """,
            to: defaultCustom(environment)
        )

        let detection = environment.manager.detectSchema()
        guard case .unverifiable = detection else {
            Issue.record("首项带 case 条件时无法确认启动方案，实际: \(detection)")
            return
        }
        expectInstallRefused(environment, .schemaUnverifiable("schema_list 首项带 case: 条件，无法确认启动方案"))
        expectNothingWritten(environment)
    }

    @Test("带 case 条件的条目不影响落在无条件条目上的保存记录")
    func conditionalEntryDoesNotAffectValidRecord() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        try write(
            """
            patch:
              schema_list:
                - case: [mode/flypy]
                  schema: double_pinyin_flypy
                - schema: double_pinyin_abc

            """,
            to: defaultCustom(environment)
        )
        try write("var:\n  previously_selected_schema: double_pinyin_abc\n", to: userYAML(environment))

        #expect(environment.manager.detectSchema() == .confirmed("double_pinyin_abc"))
        #expect(try environment.manager.install().schemaID == "double_pinyin_abc")
    }

    @Test("读不到有效 schema_list：拒绝安装，不回退到猜测的方案路径")
    func missingSchemaListRefusesInstallWithoutGuessing() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        try FileManager.default.removeItem(at: systemDefault(environment))

        #expect(environment.manager.detectSchema() == .unavailable)
        expectInstallRefused(environment, .schemaUnverifiable(
            "读不到有效的 schema_list（鼠须管数据目录中没有 default.yaml，或列表为空）"
        ))
        expectNothingWritten(environment)
    }

    @Test("default 配置含无法可靠解析的结构：拒绝安装，不把锚点等语法当成方案 ID")
    func unparsableDefaultConfigurationRefusesInstall() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        // 锚点写法：朴素逐行解析会把 “&a double_pinyin_flypy” 当成方案 ID 并据此写入文件。
        try write(
            """
            patch:
              schema_list:
                - schema: &flypy double_pinyin_flypy

            """,
            to: defaultCustom(environment)
        )

        let detection = environment.manager.detectSchema()
        guard case .unverifiable = detection else {
            Issue.record("锚点语法应判为无法可靠解析，实际: \(detection)")
            return
        }
        expectInstallRefused(environment, .schemaUnverifiable("default.custom.yaml 含无法可靠解析的 YAML 结构：暂不支持的语法：&flypy double_pinyin_flypy"))
        expectNothingWritten(environment)
    }

    @Test("user.yaml 存在但无法解析时同样拒绝：无法区分「没有记录」与「读不到记录」")
    func unparsableUserYamlRefusesInstall() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        try write("var:\n  previously_selected_schema: \"double_pinyin\n", to: userYAML(environment))

        let detection = environment.manager.detectSchema()
        guard case .unverifiable = detection else {
            Issue.record("user.yaml 无法解析时应拒绝，实际: \(detection)")
            return
        }
        let before = treeState(environment)
        do {
            _ = try environment.manager.install()
            Issue.record("user.yaml 无法解析时不应安装")
        } catch let error as RimePluginError {
            guard case .schemaUnverifiable = error else {
                Issue.record("错误类型不符: \(error)")
                return
            }
        }
        expectNothingWritten(environment)
        #expect(treeState(environment) == before)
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

        // 备份根目录的位置被普通文件占着：与其他写入点一样，父目录链校验在任何
        // 磁盘变更之前拒绝，报的是路径类型而不是备份失败。
        do {
            _ = try environment.manager.install()
            Issue.record("备份目录位置被普通文件占用时应中止安装")
        } catch let error as RimePluginError {
            #expect(error == .unsupportedPathState(backups.path, "普通文件"))
        }

        // 备份根目录不可写：备份本身失败，同样中止且原配置不动。
        try FileManager.default.removeItem(at: backups)
        try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: backups.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: backups.path)
        }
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

    /// 用户自己放在 lua/ 目录下的同名插件：没有安装清单能证明它属于鹤影。
    private func seedForeignPlugin(_ environment: Environment, contents: Data) throws {
        try FileManager.default.createDirectory(
            at: environment.paths.pluginFileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try contents.write(to: environment.paths.pluginFileURL)
    }

    @Test("无清单的预存同名 Lua：直接卸载被拒绝，文件逐字节保留")
    func uninstallRefusesForeignPluginWithoutManifest() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        let foreign = Data("-- 用户自己的 heying_notifier.lua\nreturn { func = function() return 2 end }\n".utf8)
        try seedForeignPlugin(environment, contents: foreign)
        let userCustom = "patch:\n  \"menu/page_size\": 9\n"
        try Data(userCustom.utf8).write(to: environment.custom)

        do {
            _ = try environment.manager.uninstall()
            Issue.record("没有安装清单时不得删除预存的同名插件文件")
        } catch let error as RimePluginError {
            guard case .pluginOwnershipUnproven(let path) = error else {
                Issue.record("错误类型不符: \(error)")
                return
            }
            #expect(path == environment.paths.pluginFileURL.path)
        }

        // 逐字节保留；用户配置未被触碰；没有留下清单，也没有产生备份目录。
        #expect(try Data(contentsOf: environment.paths.pluginFileURL) == foreign)
        #expect(try String(contentsOf: environment.custom, encoding: .utf8) == userCustom)
        #expect(environment.manager.installedManifest() == nil)
        #expect(!FileManager.default.fileExists(atPath: environment.paths.backupsDirectory.path))
    }

    @Test("无清单的预存同名 Lua：安装拒绝覆盖，不注入配置、不写清单")
    func installRefusesForeignPluginWithoutManifest() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        let foreign = Data("-- 用户自己的 heying_notifier.lua\n".utf8)
        try seedForeignPlugin(environment, contents: foreign)
        let userCustom = "patch:\n  \"menu/page_size\": 9\n"
        try Data(userCustom.utf8).write(to: environment.custom)

        do {
            _ = try environment.manager.install()
            Issue.record("没有安装清单时不得覆盖预存的同名插件文件")
        } catch let error as RimePluginError {
            guard case .pluginOwnershipUnproven(let path) = error else {
                Issue.record("错误类型不符: \(error)")
                return
            }
            #expect(path == environment.paths.pluginFileURL.path)
        }

        #expect(try Data(contentsOf: environment.paths.pluginFileURL) == foreign)
        #expect(try String(contentsOf: environment.custom, encoding: .utf8) == userCustom)
        #expect(environment.manager.installedManifest() == nil)
        #expect(!FileManager.default.fileExists(atPath: environment.paths.backupsDirectory.path))
    }

    @Test("无清单的预存同名 Lua：安装后卸载的完整序列里文件逐字节保留、零副作用")
    func installThenUninstallPreservesForeignPluginByteForByte() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        let foreign = Data("-- 用户自己的 heying_notifier.lua\n-- 第二行\n\n".utf8)
        try seedForeignPlugin(environment, contents: foreign)
        let userCustom = "patch:\n  \"menu/page_size\": 9\n"
        try Data(userCustom.utf8).write(to: environment.custom)

        for installFirst in [true, false] {
            do {
                if installFirst {
                    _ = try environment.manager.install()
                } else {
                    _ = try environment.manager.uninstall()
                }
                Issue.record("无清单时安装与卸载都必须拒绝")
            } catch let error as RimePluginError {
                guard case .pluginOwnershipUnproven = error else {
                    Issue.record("错误类型不符: \(error)")
                    return
                }
            }
            #expect(try Data(contentsOf: environment.paths.pluginFileURL) == foreign)
            #expect(try String(contentsOf: environment.custom, encoding: .utf8) == userCustom)
            #expect(environment.manager.installedManifest() == nil)
        }

        // 与目录初始状态完全一致：没有清单、没有备份、没有多出任何文件。
        #expect(!FileManager.default.fileExists(atPath: environment.manager.installedManifestURL.path))
        #expect(!FileManager.default.fileExists(atPath: environment.paths.backupsDirectory.path))
    }

    @Test("预存文件与随应用打包的插件逐字节相同但无清单：同样不接管")
    func installRefusesIdenticalPluginWithoutManifest() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        let bundled = try Data(contentsOf: Self.packageRoot.appendingPathComponent("Resources/rime/heying_notifier.lua"))
        try seedForeignPlugin(environment, contents: bundled)

        do {
            _ = try environment.manager.install()
            Issue.record("文件内容相同不等于所有权证明，无清单时仍应拒绝")
        } catch let error as RimePluginError {
            guard case .pluginOwnershipUnproven = error else {
                Issue.record("错误类型不符: \(error)")
                return
            }
        }
        #expect(try Data(contentsOf: environment.paths.pluginFileURL) == bundled)
        #expect(!FileManager.default.fileExists(atPath: environment.custom.path))
        #expect(environment.manager.installedManifest() == nil)
    }

    @Test("插件安装后被修改：重装同样拒绝覆盖，修改内容保留")
    func installRefusesModifiedPlugin() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        _ = try environment.manager.install()
        let modified = Data("-- 用户在安装后做的修改\n".utf8)
        try modified.write(to: environment.paths.pluginFileURL)
        let customBefore = try String(contentsOf: environment.custom, encoding: .utf8)

        do {
            _ = try environment.manager.install()
            Issue.record("插件被修改后重装不应静默覆盖用户的修改")
        } catch let error as RimePluginError {
            guard case .installedFileModified(let path) = error else {
                Issue.record("错误类型不符: \(error)")
                return
            }
            #expect(path == environment.paths.pluginFileURL.path)
        }
        #expect(try Data(contentsOf: environment.paths.pluginFileURL) == modified)
        #expect(try String(contentsOf: environment.custom, encoding: .utf8) == customBefore)
    }

    @Test("安装清单证明所有权：重装可替换插件，卸载可移除")
    func manifestProvesOwnershipForReplaceAndRemoval() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        _ = try environment.manager.install()
        // 清单存在且哈希一致：重装允许覆盖，并按新内容更新清单。
        let result = try environment.manager.install()
        #expect(result.alreadyInstalled)
        let manifest = try #require(environment.manager.installedManifest())
        #expect(manifest.pluginSHA256 == sha256(try Data(contentsOf: environment.paths.pluginFileURL)))

        _ = try environment.manager.uninstall()
        #expect(!FileManager.default.fileExists(atPath: environment.paths.pluginFileURL.path))
        #expect(environment.manager.installedManifest() == nil)
    }

    @Test("插件文件已不存在且无清单：卸载拒绝，不猜测清理任何配置")
    func uninstallWithoutManifestOrPluginRefusesToGuess() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        // 清单丢失后插件也已被手动删除；配置里可能留有带标记的注入块，
        // 但没有清单就无法定位，绝不按猜测的方案路径去改写文件。
        let orphan = "patch:\n  \"menu/page_size\": 9\n# [HeYing] begin\n# [HeYing] end\n"
        try Data(orphan.utf8).write(to: environment.custom)

        do {
            _ = try environment.manager.uninstall()
            Issue.record("无清单且无插件时不得猜测清理范围")
        } catch let error as RimePluginError {
            guard case .pluginOwnershipUnproven = error else {
                Issue.record("错误类型不符: \(error)")
                return
            }
        }
        #expect(try String(contentsOf: environment.custom, encoding: .utf8) == orphan)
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

    private func writeManifest(_ manifest: RimeInstalledManifest, to environment: Environment) throws {
        try JSONEncoder().encode(manifest).write(
            to: environment.manager.installedManifestURL,
            options: .atomic
        )
    }

    // MARK: - 安装是否仍然有效（状态不能只看插件文件是否存在）

    @Test("安装记录与当前 Rime 配置对不上：显示「安装已失效」而不是「已安装，待连接」")
    func staleInstallIsReportedAsNeedingRepair() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        _ = try environment.manager.install()
        #expect(environment.manager.status(runtimeConnected: false) == .installedNotConnected)

        // 复现行尾注释缺陷留下的现场：清单里的方案 ID 带着注释文本，注入落在一个
        // 鼠须管永远不会加载的文件名上。插件文件存在，Rime 实际没有加载它。
        let staleSchemaID = "double_pinyin_flypy  # 小鹤双拼（默认）"
        let staleTarget = environment.rime.appendingPathComponent("\(staleSchemaID).custom.yaml")
        let pluginData = try Data(contentsOf: environment.paths.pluginFileURL)
        let staleData = try Data(contentsOf: environment.custom)
        try staleData.write(to: staleTarget, options: .atomic)
        try FileManager.default.removeItem(at: environment.custom)
        try writeManifest(
            RimeInstalledManifest(
                schemaID: staleSchemaID,
                installedAt: "2026-12-13T05:58:30Z",
                pluginPath: environment.paths.pluginFileURL.path,
                pluginSHA256: sha256(pluginData),
                configurationPath: staleTarget.path,
                configurationSHA256: sha256(staleData),
                configurationExistedBefore: true
            ),
            to: environment
        )
        #expect(environment.manager.detectSchema() == .unique("double_pinyin_flypy"))
        #expect(environment.manager.status(runtimeConnected: false) == .installNeedsRepair)
        // 已连接说明 Rime 确实加载了插件，以运行时事实为准。
        #expect(environment.manager.status(runtimeConnected: true) == .connected)

        // 重新安装：错误文件名上的注入被迁移掉，安装落到当前启动方案的配置文件。
        let reinstalled = try environment.manager.install()
        #expect(reinstalled.schemaID == "double_pinyin_flypy")
        #expect(!FileManager.default.fileExists(atPath: staleTarget.path))
        #expect(environment.manager.installedManifest()?.schemaID == "double_pinyin_flypy")
        #expect(environment.manager.status(runtimeConnected: false) == .installedNotConnected)

        // 注入条目被用户删掉：插件文件还在，但配置里已经没有处理器。
        try write("patch:\n  \"key_binder/bindings/+\": []\n", to: environment.custom)
        #expect(environment.manager.status(runtimeConnected: false) == .installNeedsRepair)
        _ = try environment.manager.install()
        #expect(environment.manager.status(runtimeConnected: false) == .installedNotConnected)

        // 启动方案换成另一个双拼：插件只注入在旧方案的配置里，不会被加载。
        try write(
            "patch:\n  schema_list:\n    - schema: double_pinyin_flypy\n    - schema: double_pinyin_abc\n",
            to: defaultCustom(environment)
        )
        // 多个候选且无可采信记录：识别不出启动方案，不能断言安装失效。
        #expect(environment.manager.status(runtimeConnected: false) == .installedNotConnected)
        try write("var:\n  previously_selected_schema: double_pinyin_abc\n", to: userYAML(environment))
        #expect(environment.manager.status(runtimeConnected: false) == .installNeedsRepair)

        // 用户只是暂时切到非双拼方案：原方案的安装并没有失效。
        try write(
            "patch:\n  schema_list:\n    - schema: double_pinyin_flypy\n    - schema: rime_ice\n",
            to: defaultCustom(environment)
        )
        try write("var:\n  previously_selected_schema: rime_ice\n", to: userYAML(environment))
        #expect(environment.manager.detectSchema() == .notDoublePinyin("rime_ice"))
        #expect(environment.manager.status(runtimeConnected: false) == .installedNotConnected)
    }

    // MARK: - 真实配置形态

    @Test("真实配置形态：default.custom.yaml 的行尾注释不进方案 ID，注入写进能被加载的文件")
    func trailingCommentsInDefaultCustomDoNotLeakIntoSchemaID() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        // 与故障现场一致：雾凇自带的 default.yaml 被这份 default.custom.yaml 整表覆盖，
        // 两个条目都带行尾注释，user.yaml 里没有保存过方案选择。
        try write(
            "schema_list:\n  - schema: rime_ice               # 雾凇拼音（全拼）\n"
                + "  - schema: double_pinyin          # 自然码双拼\n",
            to: userDefault(environment)
        )
        try write(
            """
            patch:
              schema_list:
                - schema: double_pinyin_flypy  # 小鹤双拼（默认）
                - schema: rime_ice             # 雾凇拼音（全拼备用）

            """,
            to: defaultCustom(environment)
        )

        #expect(environment.manager.detectSchema() == .unique("double_pinyin_flypy"))
        let result = try environment.manager.install()
        #expect(result.schemaID == "double_pinyin_flypy")
        #expect(result.configurationPath.path == environment.custom.path)
        #expect(environment.manager.installedManifest()?.schemaID == "double_pinyin_flypy")
        let names = try FileManager.default.contentsOfDirectory(atPath: environment.rime.path)
        #expect(!names.contains { $0.contains("#") })
    }

    @Test("发行版自带的 default.yaml 使用流式集合：与方案识别无关的段落不能让整份配置无法解析")
    func distributionDefaultYAMLWithFlowSyntaxDoesNotBlockDetection() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        // 改写自雾凇拼音的 default.yaml：标点、按键绑定、正则段落用了「引号键 + 空格 +
        // 冒号」与单行流式映射 / 序列（含嵌套）。这些段落与方案识别无关，但必须能读过去。
        try write(
            """
            config_version: '2026-02-06'
            schema_list:
              - schema: rime_ice               # 雾凇拼音（全拼）
              - schema: double_pinyin_flypy    # 小鹤双拼
            menu:
              page_size: 5  # 候选词个数
              select_last_character: "bracketright"  # 右中括号 ]
            switcher:
              hotkeys:
                - { when: always, toggle: ascii_punct, accept: Control+Shift+3 }  # 切换中英标点
                - F4
              save_options:
                - full_shape
                - traditionalization
              switch_key:
                Caps_Lock: clear      # commit_code | commit_text | clear
                Shift_L: commit_code
            ascii_composer:
              good_old_caps_lock: true  # true | false
            punctuator:
              full_shape:
                ' ' : { commit: '　' }
                '''' : { pair: [ '‘', '’' ] }
                '"' : { pair: [ '“', '”' ] }
                ':' : { commit: ： }
                '\\' : [ 、, ＼ ]
                '[' : [ 「, 【, 〔, ［ ]
                '<' : [ 《, 〈, «, ‹ ]
              half_shape:
                ',' : { commit: ， }
                '<' : [ 《, 〈, «, ‹ ]
            recognizer:
              patterns:
                email: "^[A-Za-z][-_.0-9A-Za-z]*@.*$"  # email @ 之后不上屏
                uppercase: "[A-Z][-_+.'0-9A-Za-z]*$"
            key_binder:
              bindings:
                - {accept: KP_1, send: 1, when: composing}
                - { when: composing, accept: Alt+Left, send: Shift+Left }

            """,
            to: userDefault(environment)
        )

        // 用户目录的 default.yaml 整体遮蔽数据包里的同名文件：启动方案是列表首项的全拼。
        #expect(environment.manager.detectSchema() == .notDoublePinyin("rime_ice"))
        expectInstallRefused(environment, .schemaNotDoublePinyin("rime_ice"))

        try write(
            """
            patch:
              schema_list:
                - schema: double_pinyin_flypy  # 小鹤双拼（默认）
                - schema: rime_ice             # 雾凇拼音（全拼备用）

            """,
            to: defaultCustom(environment)
        )
        #expect(environment.manager.detectSchema() == .unique("double_pinyin_flypy"))
        #expect(try environment.manager.install().schemaID == "double_pinyin_flypy")
    }

    // MARK: - 鼠须管的安装位置与数据布局

    @Test("新版鼠须管的数据布局：default.yaml 直接在 Contents/SharedSupport 下")
    func flatSharedSupportLayoutIsRecognized() throws {
        let environment = try makeEnvironment(layout: .flat)
        defer { cleanup(environment) }

        #expect(environment.paths.squirrelInstalled)
        #expect(environment.manager.detectSchema() == .unique("double_pinyin_flypy"))
        #expect(try environment.manager.install().schemaID == "double_pinyin_flypy")

        // 数据包自带的 default.custom.yaml 同样按平铺位置查找。
        let bundledCustom = environment.paths.systemSquirrelPath
            .appendingPathComponent("Contents/SharedSupport/default.custom.yaml")
        try write("patch:\n  schema_list:\n    - schema: double_pinyin_abc\n", to: bundledCustom)
        #expect(environment.manager.detectSchema() == .unique("double_pinyin_abc"))
    }

    @Test("仅用户级安装鼠须管（~/Library/Input Methods）：同样识别方案并安装")
    func userLevelSquirrelIsSupported() throws {
        for layout in [SquirrelDataLayout.legacy, .flat] {
            let environment = try makeEnvironment(systemSquirrel: false, userSquirrel: true, layout: layout)
            defer { cleanup(environment) }

            #expect(environment.paths.squirrelInstalled)
            #expect(environment.manager.detectSchema() == .unique("double_pinyin_flypy"))
            let result = try environment.manager.install()
            #expect(result.schemaID == "double_pinyin_flypy")
            #expect(result.configurationPath.lastPathComponent == "double_pinyin_flypy.custom.yaml")
        }
    }

    @Test("系统级与用户级各装一份鼠须管：两份配置结论一致才采信，不一致拒绝猜测")
    func twoSquirrelInstallsMustAgree() throws {
        let agreeing = try makeEnvironment(userSquirrel: true, layout: .flat)
        defer { cleanup(agreeing) }
        #expect(agreeing.manager.detectSchema() == .unique("double_pinyin_flypy"))

        let disagreeing = try makeEnvironment(
            userSquirrel: true,
            layout: .flat,
            userSquirrelDefaultYAML: "schema_list:\n  - schema: double_pinyin_abc\n"
        )
        defer { cleanup(disagreeing) }
        guard case .unverifiable(let reason) = disagreeing.manager.detectSchema() else {
            Issue.record("两份鼠须管的配置结论不一致时应判为无法确认，实际: \(disagreeing.manager.detectSchema())")
            return
        }
        #expect(reason.contains("系统级与用户级"))
        expectInstallRefused(disagreeing, .schemaUnverifiable(reason))
        expectNothingWritten(disagreeing)
    }

    // MARK: - patch 的应用顺序

    @Test("patch 按键排序应用（librime ConfigMap 是 std::map）：书写顺序不改变结果")
    func patchEntriesAreAppliedInSortedKeyOrder() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }

        // 整表写在单槽位插入之后：按书写顺序会先插入双拼、再被全拼整表覆盖；
        // librime 按键排序先应用 schema_list 再应用 schema_list/@before 0，
        // 有效列表是 [flypy, luna_pinyin]，启动方案为双拼。
        try write(
            """
            patch:
              schema_list/@before 0:
                schema: double_pinyin_flypy
              schema_list:
                - schema: luna_pinyin

            """,
            to: defaultCustom(environment)
        )
        #expect(environment.manager.detectSchema() == .unique("double_pinyin_flypy"))
        #expect(try environment.manager.install().schemaID == "double_pinyin_flypy")
        _ = try environment.manager.uninstall()

        // 镜像写法：按键排序后全拼被插到首位，启动方案不是双拼——不能因为它在
        // 书写顺序里靠后、被整表覆盖，就认定双拼会启动并替它写入配置。
        try write(
            """
            patch:
              schema_list/@before 0:
                schema: luna_pinyin
              schema_list:
                - schema: double_pinyin_flypy

            """,
            to: defaultCustom(environment)
        )
        #expect(environment.manager.detectSchema() == .notDoublePinyin("luna_pinyin"))
    }

    // MARK: - 备份目录的父目录链

    @Test("备份根目录是符号链接：任何写入之前拒绝，不穿透到链接目标")
    func symlinkedBackupRootIsRefused() throws {
        let environment = try makeEnvironment()
        defer { cleanup(environment) }
        try FileManager.default.createDirectory(
            at: environment.paths.appSupportDirectory,
            withIntermediateDirectories: true
        )
        let outside = environment.home.appendingPathComponent("outside-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            at: environment.paths.backupsDirectory,
            withDestinationURL: outside
        )

        expectInstallRefused(
            environment,
            .unsupportedPathState(environment.paths.backupsDirectory.path, "符号链接")
        )
        #expect(try FileManager.default.contentsOfDirectory(atPath: outside.path).isEmpty)

        // 卸载同样先备份：安装正常完成后把备份根目录换成链接，卸载必须拒绝且不留下改动。
        try FileManager.default.removeItem(at: environment.paths.backupsDirectory)
        _ = try environment.manager.install()
        try FileManager.default.removeItem(at: environment.paths.backupsDirectory)
        try FileManager.default.createSymbolicLink(
            at: environment.paths.backupsDirectory,
            withDestinationURL: outside
        )
        let before = treeState(environment)
        do {
            _ = try environment.manager.uninstall()
            Issue.record("备份根目录是符号链接时应当拒绝卸载")
        } catch let error as RimePluginError {
            #expect(error == .unsupportedPathState(environment.paths.backupsDirectory.path, "符号链接"))
        }
        #expect(treeState(environment) == before)
        #expect(try FileManager.default.contentsOfDirectory(atPath: outside.path).isEmpty)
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
