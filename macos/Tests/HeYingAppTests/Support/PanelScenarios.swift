import Foundation
import HeYingCore

/// 面板场景：全部由真实的融合状态机排练出来（`FusionScript`），不手工拼装快照字段。
/// 截图测试与几何测试共用同一份场景，截图里看到的和断言里量到的是同一批输入。
enum PanelScenarios {
    struct Scenario {
        let file: String
        let title: String
        let snapshot: FusionSnapshot
        let rimeStatus: RimePluginStatus
        let settings: AppSettings
    }

    /// 键位面板的全部场景。
    static func keymap() -> [Scenario] {
        var list: [Scenario] = []

        func add(
            _ file: String,
            _ title: String,
            _ script: FusionScript,
            _ status: RimePluginStatus,
            settings: AppSettings = AppSettings()
        ) {
            list.append(Scenario(
                file: file,
                title: title,
                snapshot: script.snapshot,
                rimeStatus: status,
                settings: settings
            ))
        }

        /// 你好已上屏，当前组合 ui（shi）待定。
        func typingHello() -> FusionScript {
            var script = FusionScript()
            script.connectRime()
            script.type("ni")
            script.commit("你")
            script.type("hc")
            script.commit("好")
            script.type("ui")
            return script
        }

        var empty = FusionScript()
        empty.connectRime()
        add("empty", "空输入（Rime 已连接）", empty, .connected)

        var initialPhase = FusionScript()
        initialPhase.connectRime()
        initialPhase.type("ni")
        add("phase-initial", "声母相位：已打 ni，待下一个声母", initialPhase, .connected)

        var finalPhase = FusionScript()
        finalPhase.connectRime()
        finalPhase.type("ni")
        finalPhase.type("h")
        add("phase-final", "韵母相位：已打 ni h", finalPhase, .connected)

        add("typing", "输入中：你好已上屏，当前 ui", typingHello(), .connected)

        var afterglow = typingHello()
        afterglow.advance(0.18)
        add("afterglow", "按键余晖", afterglow, .connected)

        var history = FusionScript()
        history.connectRime()
        for (code, text) in [("nihc", "你好"), ("uijp", "世界"), ("womf", "我们"), ("jbtm", "今天")] {
            history.type(code)
            history.commit(text)
        }
        history.type("hel")
        add("history", "四段历史 + 当前输入（放不下先省略最旧）", history, .connected)

        // k + i 在小鹤里拼不出任何音节。
        var invalid = FusionScript()
        invalid.connectRime()
        invalid.type("ki")
        add("invalid", "非法拼音：ki", invalid, .connected)

        var punctuation = FusionScript()
        punctuation.connectRime()
        punctuation.type("ni")
        punctuation.commit("你")
        punctuation.commitDirect("，")
        punctuation.type("hc")
        add("punctuation", "中文标点", punctuation, .connected)

        var unbound = FusionScript()
        unbound.type("ni")
        unbound.press(.space)
        unbound.type("hc")
        add("unbound-squirrel", "未安装鼠须管：无上屏字段", unbound, .squirrelNotInstalled)
        add("unbound-plugin", "从未安装插件：无上屏字段", unbound, .pluginNotInstalled)

        var waiting = FusionScript()
        waiting.installPlugin()
        waiting.type("ni")
        add("bound-waiting", "已绑定待连接：行尾极简提示", waiting, .installedNotConnected)
        add("bound-repair", "安装失效：行尾极简提示", waiting, .installNeedsRepair)

        var fullPinyin = FusionScript(inputSourceKind: .fullPinyin)
        fullPinyin.type("nihaoma")
        add("full-pinyin", "全拼输入", fullPinyin, .connected)

        var english = FusionScript()
        english.connectRime()
        english.setAsciiMode(true)
        english.type("hello")
        add("english", "英文（鼠须管英文模式）", english, .connected)

        var paused = typingHello()
        paused.pause()
        add("paused", "已暂停", paused, .connected)

        var noPermission = FusionScript()
        noPermission.setPermission(false)
        add("missing-permission", "缺少输入监控权限", noPermission, .connected)

        var blacklisted = FusionScript()
        blacklisted.setFrontmost("com.apple.keychainaccess")
        add("blacklisted", "黑名单应用：不画按键", blacklisted, .connected)

        var stutterSettings = AppSettings()
        stutterSettings.hintMode = .stutter

        var stutterHidden = FusionScript(hintMode: .stutter)
        stutterHidden.connectRime()
        stutterHidden.type("ni")
        add("stutter-hidden", "卡顿提示未激活：只有大字母", stutterHidden, .connected, settings: stutterSettings)

        var stutterActive = FusionScript(hintMode: .stutter)
        stutterActive.connectRime()
        stutterActive.type("n")
        stutterActive.advance(1.6)
        add("stutter-active", "卡顿提示已激活：大声韵母 + 小字母", stutterActive, .connected, settings: stutterSettings)

        var stutterCommitted = FusionScript(hintMode: .stutter)
        stutterCommitted.connectRime()
        stutterCommitted.type("ni")
        stutterCommitted.commit("你")
        stutterCommitted.advance(1.6)
        add("stutter-empty-phase", "卡顿提示：已上屏一段，停顿后提示初始相位", stutterCommitted, .connected, settings: stutterSettings)

        // 长内容：当前组合一口气打了五个双字词（我们今天晚上一起吃饭），还没上屏。
        var longCurrent = FusionScript()
        longCurrent.connectRime()
        longCurrent.type("womfjbtmwjuhyiqiiifj")
        add("long-current", "长内容：当前组合十个音节都没上屏", longCurrent, .connected)

        // 长历史：五个已上屏的双字词 + 当前输入，超出三段上限也超出行宽。
        var longHistory = FusionScript()
        longHistory.connectRime()
        for (code, text) in [("nihc", "你好"), ("uijp", "世界"), ("womf", "我们"), ("jbtm", "今天"), ("wjuh", "晚上")] {
            longHistory.type(code)
            longHistory.commit(text)
        }
        longHistory.type("yiqi")
        add("long-history", "长内容：五段历史 + 当前输入", longHistory, .connected)

        return list
    }

    /// 完整面板的全部场景。
    static func fullPanel() -> [Scenario] {
        var list: [Scenario] = []

        func add(_ file: String, _ title: String, _ script: FusionScript, _ status: RimePluginStatus, settings: AppSettings = AppSettings()) {
            list.append(Scenario(file: file, title: title, snapshot: script.snapshot, rimeStatus: status, settings: settings))
        }

        var typing = FusionScript()
        typing.connectRime()
        typing.type("ni")
        typing.commit("你")
        typing.type("hc")
        typing.commit("好")
        typing.type("ui")

        var unbound = FusionScript()
        unbound.type("ni")
        unbound.press(.space)
        unbound.type("hc")

        var waiting = FusionScript()
        waiting.installPlugin()
        waiting.type("ni")

        // D12：完整面板上屏一行的四种状态。
        add("full-d12-1-squirrel-missing", "① 未安装鼠须管", unbound, .squirrelNotInstalled)
        add("full-d12-2-plugin-missing", "② 从未安装插件", unbound, .pluginNotInstalled)
        add("full-d12-3-waiting", "③ 已绑定，待连接", waiting, .installedNotConnected)
        add("full-d12-4-needs-repair", "④ 安装失效，需重装", waiting, .installNeedsRepair)
        add("full-d12-5-connected", "对照：已连接", typing, .connected)

        var stutterSettings = AppSettings()
        stutterSettings.hintMode = .stutter
        var stutterHidden = FusionScript(hintMode: .stutter)
        stutterHidden.connectRime()
        stutterHidden.type("ni")
        add("full-stutter-hidden", "卡顿提示未激活", stutterHidden, .connected, settings: stutterSettings)

        var stutterActive = FusionScript(hintMode: .stutter)
        stutterActive.connectRime()
        stutterActive.type("n")
        stutterActive.advance(1.6)
        add("full-stutter-active", "卡顿提示已激活", stutterActive, .connected, settings: stutterSettings)

        var paused = typing
        paused.pause()
        add("full-paused", "已暂停", paused, .connected)

        var english = FusionScript()
        english.connectRime()
        english.setAsciiMode(true)
        english.type("hello")
        add("full-english", "英文输入", english, .connected)
        return list
    }
}
