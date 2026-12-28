import LogicMouseCore
import SwiftUI

struct ProfileDetail: View {
    private enum Tab { case buttons, sensor }
    let model: AppModel
    let info: MouseInfo
    @State private var tab = Tab.buttons

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Picker("页面", selection: $tab) {
                    Text("按键").tag(Tab.buttons)
                    Text("DPI 与回报率").tag(Tab.sensor)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Spacer()
                ProfileUsage(model: model, number: model.selectedProfile)
            }
            .padding(12)
            Divider()
            if let profile = model.current {
                switch tab {
                case .buttons: ButtonsPage(model: model, profile: profile.draft)
                case .sensor:
                    SensorPage(profile: profile.draft, info: info,
                               activeStage: profile.number == model.activeProfile ? model.dpi?.stage : nil,
                               selectStage: { stage in Task { await model.selectDPIStage(stage) } },
                               edit: { change in model.edit(change) })
                }
            }
        }
    }
}

/// 右上角：这套配置何时生效、用于哪些应用。
private struct ProfileUsage: View {
    let model: AppModel
    let number: Int

    var body: some View {
        let rules = model.book.rules(for: number)
        HStack(spacing: 8) {
            if model.current?.isDamaged == true {
                Label("鼠标里这套配置已损坏，下面是出厂内容", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .lineLimit(1)
                Button("修复") { Task { await model.repair(number) } }
            } else if !model.book.rules.isEmpty, number == model.book.defaultProfile {
                Text("没有单独设置的应用都使用这套配置").foregroundStyle(.secondary).lineLimit(1)
            } else if number != model.activeProfile, rules.isEmpty {
                Label("鼠标正在使用“\(model.book.name(of: model.activeProfile))”，这里的设置暂不生效", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .lineLimit(1)
                Button(model.book.rules.isEmpty ? "设为当前配置" : "设为默认配置") { Task { await model.activate(number) } }
            }
            ForEach(rules) { rule in
                Menu {
                    Button("不再用于“\(rule.name)”") { Task { await model.removeRule(rule.bundleID) } }
                } label: {
                    Label { Text(rule.name) } icon: { AppIcon(path: rule.path, size: 16) }
                }
                .fixedSize()
            }
            Button("用于应用…", systemImage: "plus") {
                if let app = AppChooser.choose(profile: number) { Task { await model.assign(app) } }
            }
            .help("切换到这个应用时，自动使用这套配置")
        }
        .disabled(model.isBusy)
    }
}
