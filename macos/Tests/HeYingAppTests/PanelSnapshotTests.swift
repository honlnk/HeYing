import AppKit
import HeYingCore
import SwiftUI
import Testing
@testable import HeYingApp

/// 面板离屏截图。未设置 `HEYING_SNAPSHOT_DIR` 时整套跳过；运行方式：
///
///     HEYING_SNAPSHOT_DIR=/tmp/heying-snapshots swift test --filter 面板截图
///
/// 场景见 `PanelScenarios`：全部由真实的融合状态机排练出来（`FusionScript`），不手工拼装快照字段。
@Suite("面板截图", .enabled(if: PanelSnapshots.directory != nil))
@MainActor
struct PanelSnapshotTests {
    // MARK: - 键位面板

    @Test("键位面板：全部状态 × 浅色 / 深色")
    func keymapPanelStates() throws {
        let scenarios = PanelScenarios.keymap()
        for appTheme in [AppTheme.light, AppTheme.dark] {
            let theme = PanelTestViews.theme(appTheme)
            for (index, chunk) in scenarios.chunked(into: 6).enumerated() {
                var items: [(title: String, image: NSBitmapImageRep)] = []
                for scenario in chunk {
                    let image = PanelSnapshots.render(PanelTestViews.keymapPanel(scenario, theme: theme), size: PanelTestViews.keymapSize(theme))
                    _ = try PanelSnapshots.save(image, name: "keymap-\(scenario.file)-\(appTheme.rawValue)")
                    items.append((scenario.title, image))
                }
                _ = try PanelSnapshots.save(
                    PanelSnapshots.sheet(items, columns: 2),
                    name: "keymap-states-\(appTheme.rawValue)-\(index + 1)"
                )
            }
        }
    }

    @Test("键位面板：三档字号")
    func keymapPanelScales() throws {
        guard let typing = PanelTestViews.scenario(PanelScenarios.keymap(), named: "typing"),
              let invalid = PanelTestViews.scenario(PanelScenarios.keymap(), named: "invalid") else {
            Issue.record("缺少场景")
            return
        }
        for appTheme in [AppTheme.light, AppTheme.dark] {
            var items: [(title: String, image: NSBitmapImageRep)] = []
            for scale in FontScale.allCases {
                let theme = PanelTestViews.theme(appTheme, scale: scale)
                for source in [typing, invalid] {
                    items.append((
                        "\(scale.displayName)字号 · \(source.title)",
                        PanelSnapshots.render(PanelTestViews.keymapPanel(source, theme: theme), size: PanelTestViews.keymapSize(theme))
                    ))
                }
            }
            _ = try PanelSnapshots.save(PanelSnapshots.sheet(items, columns: 2), name: "keymap-scales-\(appTheme.rawValue)")
        }
    }

    @Test("键位面板：不同透明度叠在工作背景右上角")
    func keymapPanelOpacity() throws {
        guard let typing = PanelTestViews.scenario(PanelScenarios.keymap(), named: "typing") else {
            Issue.record("缺少场景")
            return
        }
        let backgrounds: [AppTheme: [PanelSnapshots.BackgroundKind]] = [
            .light: [.documentLight, .colorful],
            .dark: [.codeDark, .colorful]
        ]
        for (appTheme, kinds) in backgrounds {
            let theme = PanelTestViews.theme(appTheme)
            let panel = PanelSnapshots.render(PanelTestViews.keymapPanel(typing, theme: theme), size: PanelTestViews.keymapSize(theme))
            var items: [(title: String, image: NSBitmapImageRep)] = []
            for opacity in [1.0, 0.8, 0.5] {
                for kind in kinds {
                    let background = PanelSnapshots.makeBackground(kind, size: CGSize(width: 760, height: 420))
                    let image = PanelSnapshots.composite(panel: panel, over: background, alpha: CGFloat(opacity))
                    _ = try PanelSnapshots.save(
                        image,
                        name: "keymap-opacity-\(appTheme.rawValue)-\(kind.rawValue)-\(Int(opacity * 100))"
                    )
                    items.append(("\(appTheme.displayName) · 不透明度 \(Int(opacity * 100))% · \(kind.rawValue)", image))
                }
            }
            _ = try PanelSnapshots.save(PanelSnapshots.sheet(items, columns: 2), name: "keymap-opacity-\(appTheme.rawValue)")
        }
    }

    // MARK: - 完整面板

    @Test("完整面板：D12 四种状态与其余状态")
    func fullPanelStates() throws {
        let scenarios = PanelScenarios.fullPanel()
        for appTheme in [AppTheme.light, AppTheme.dark] {
            var items: [(title: String, image: NSBitmapImageRep)] = []
            for source in scenarios {
                let image = PanelSnapshots.render(
                    PanelTestViews.fullPanel(source, appTheme: appTheme, scale: .medium),
                    size: PanelTestViews.fullPanelSize(scale: .medium)
                )
                _ = try PanelSnapshots.save(image, name: "\(source.file)-\(appTheme.rawValue)")
                items.append((source.title, image))
            }
            _ = try PanelSnapshots.save(
                PanelSnapshots.sheet(Array(items.prefix(5)), columns: 2),
                name: "full-d12-\(appTheme.rawValue)"
            )
        }
    }

    @Test("完整面板：三档字号")
    func fullPanelScales() throws {
        guard let typing = PanelTestViews.scenario(PanelScenarios.fullPanel(), named: "full-d12-5-connected") else {
            Issue.record("缺少场景")
            return
        }
        for appTheme in [AppTheme.light, AppTheme.dark] {
            for scale in FontScale.allCases {
                let panel = PanelTestViews.fullPanel(typing, appTheme: appTheme, scale: scale)
                let image = PanelSnapshots.render(panel, size: PanelTestViews.fullPanelSize(scale: scale))
                _ = try PanelSnapshots.save(image, name: "full-scale-\(scale.rawValue)-\(appTheme.rawValue)")
                // 最小尺寸：键盘键最窄，标注最容易放不下。
                let minimum = CGSize(
                    width: CGFloat(FullPanelLayout.minimumWidth),
                    height: CGFloat(FullPanelLayout.minimumHeight(scale: scale.factor))
                )
                let smallest = PanelSnapshots.render(panel, size: minimum)
                _ = try PanelSnapshots.save(smallest, name: "full-minimum-\(scale.rawValue)-\(appTheme.rawValue)")
            }
        }
    }

    @Test("完整面板：不同透明度叠在工作背景右上角")
    func fullPanelOpacity() throws {
        guard let typing = PanelTestViews.scenario(PanelScenarios.fullPanel(), named: "full-d12-5-connected") else {
            Issue.record("缺少场景")
            return
        }
        let backgrounds: [AppTheme: PanelSnapshots.BackgroundKind] = [
            .light: .documentLight,
            .dark: .codeDark
        ]
        for (appTheme, kind) in backgrounds {
            let panel = PanelSnapshots.render(
                PanelTestViews.fullPanel(typing, appTheme: appTheme, scale: .medium),
                size: PanelTestViews.fullPanelSize(scale: .medium)
            )
            for opacity in [1.0, 0.8, 0.5] {
                let background = PanelSnapshots.makeBackground(kind, size: CGSize(width: 1180, height: 780))
                _ = try PanelSnapshots.save(
                    PanelSnapshots.composite(panel: panel, over: background, alpha: CGFloat(opacity)),
                    name: "full-opacity-\(appTheme.rawValue)-\(Int(opacity * 100))"
                )
            }
        }
    }
}

private extension Array {
    func chunked(into size: Int) -> [[Element]] {
        guard size > 0, !isEmpty else { return isEmpty ? [] : [self] }
        return stride(from: 0, to: count, by: size).map { Array(self[$0..<Swift.min($0 + size, count)]) }
    }
}
