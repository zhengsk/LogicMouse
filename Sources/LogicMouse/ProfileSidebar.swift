import LogicMouseCore
import SwiftUI

struct ProfileSidebar: View {
    let model: AppModel
    @State private var renaming: Int?

    var body: some View {
        List(selection: Binding(get: { model.selectedProfile }, set: { model.selectedProfile = $0 ?? model.selectedProfile })) {
            Section("配置") {
                ForEach(model.profiles) { profile in
                    let rules = model.book.rules(for: profile.number)
                    ProfileRow(name: model.book.name(of: profile.number), status: status(profile, rules),
                               appPaths: rules.map(\.path), isActive: profile.number == model.activeProfile,
                               isDirty: profile.isDirty)
                        .tag(profile.number)
                        .contextMenu { ProfileMenu(model: model, profile: profile) { renaming = profile.number } }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button("为应用添加配置…", systemImage: "plus") {
                if let app = AppChooser.choose(profile: 0) { Task { await model.addProfile(for: app) } }
            }
            .buttonStyle(.borderless)
            .disabled(model.isBusy)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .sheet(item: Binding(get: { renaming.map(RenameTarget.init) }, set: { renaming = $0?.id })) { target in
            TextPrompt(title: "重命名配置", placeholder: "配置 \(target.id)", initial: model.book.name(of: target.id)) {
                model.rename(target.id, to: $0)
            }
        }
    }

    private struct RenameTarget: Identifiable { let id: Int }

    private func status(_ profile: EditableProfile, _ rules: [AppRule]) -> String {
        if profile.isDamaged { return String(localized: "内容已损坏") }
        if profile.number == model.activeProfile { return String(localized: "使用中") }
        if !rules.isEmpty { return String(localized: "切换到应用时启用") }
        if !model.book.rules.isEmpty, profile.number == model.book.defaultProfile { return String(localized: "其他应用的默认配置") }
        return profile.enabled ? String(localized: "已启用") : String(localized: "未启用")
    }
}

private struct ProfileMenu: View {
    let model: AppModel
    let profile: EditableProfile
    let rename: () -> Void

    var body: some View {
        Button(model.book.rules.isEmpty ? "设为当前配置" : "设为默认配置") { Task { await model.activate(profile.number) } }
        Button("重命名…", action: rename)
        Divider()
        Menu("复制其他配置的内容") {
            ForEach(model.profiles.filter { $0.number != profile.number }) { source in
                Button(model.book.name(of: source.number)) { model.copySettings(from: source.number, to: profile.number) }
            }
        }
        Button("恢复出厂按键和 DPI") { Task { await model.resetToFactory(profile.number) } }
        Divider()
        Button(profile.enabled ? "停用" : "启用") { Task { await model.setEnabled(!profile.enabled, profile: profile.number) } }
            .disabled(profile.enabled && !model.canDisable(profile.number))
    }
}

private struct ProfileRow: View {
    let name: String
    let status: String
    let appPaths: [String]
    let isActive: Bool
    let isDirty: Bool

    var body: some View {
        HStack {
            Image(systemName: isActive ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(isActive ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
            VStack(alignment: .leading) {
                Text(name).lineLimit(1)
                Text(status).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            HStack(spacing: -6) {
                ForEach(appPaths.prefix(3), id: \.self) { AppIcon(path: $0, size: 20) }
            }
            Circle()
                .fill(.orange)
                .frame(width: 7, height: 7)
                .opacity(isDirty ? 1 : 0)
                .help("正在等待写入鼠标")
        }
        .padding(.vertical, 2)
    }
}

struct AppIcon: View {
    let path: String
    let size: CGFloat

    var body: some View {
        Image(nsImage: icon)
            .accessibilityHidden(true)
    }

    /// Safari 等系统应用在“应用程序”里只是替身，解析后图标才不带箭头。
    /// 直接设定图片尺寸，因为菜单标签会忽略 frame。
    private var icon: NSImage {
        let file = URL(filePath: path).resolvingSymlinksInPath().path
        let image = NSWorkspace.shared.icon(forFile: file).copy() as! NSImage
        image.size = NSSize(width: size, height: size)
        return image
    }
}

@MainActor
enum AppChooser {
    static func choose(profile: Int) -> AppRule? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(filePath: "/Applications")
        panel.message = String(localized: "选择一个应用。切换到它时，鼠标会自动换成对应的配置。")
        panel.prompt = String(localized: "添加")
        guard panel.runModal() == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier else { return nil }
        return AppRule(bundleID: id, name: FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""),
                       path: url.path, profile: profile)
    }
}
