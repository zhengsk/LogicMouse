import AppKit
import ServiceManagement
import SwiftUI

@main
struct LogicMouseApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("LogicMouse", id: "main") {
            MainView(model: delegate.model, mx: delegate.mx)
                .frame(minWidth: 1080, minHeight: 640)
        }
        .defaultSize(width: 1200, height: 760)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)

        MenuBarExtra {
            MenuContent(model: delegate.model, mx: delegate.mx)
        } label: {
            MenuBarIcon(model: delegate.model)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = makeModel()
    let mx = makeMX()

    private static func makeModel() -> AppModel {
        #if DEBUG
        // `--demo <备份.json>`：不连接鼠标，用示例数据打开窗口。
        let arguments = CommandLine.arguments
        if let i = arguments.firstIndex(of: "--demo"), arguments.count > i + 1,
           let model = try? AppModel.demo(.load(from: URL(filePath: arguments[i + 1]))) { return model }
        // `--demo-disconnected`：显示没有连接鼠标时的界面。
        if arguments.contains("--demo-disconnected") { return .demoDisconnected() }
        #endif
        return AppModel()
    }

    private static func makeMX() -> MXModel {
        #if DEBUG
        // `--demo-mx`：显示 MX Master 3 的示例设置，可与上面两个参数同时使用。
        if CommandLine.arguments.contains("--demo-mx") { return .demo() }
        #endif
        return MXModel()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        if Snapshot.runIfRequested() { exit(0) }
        #endif
        model.start()
        #if DEBUG
        if !CommandLine.arguments.contains(where: { $0.hasPrefix("--demo") }) { mx.start() }
        #else
        mx.start()
        #endif
        // 开机自动启动时只留在菜单栏；手动打开时显示窗口。
        let event = NSAppleEventManager.shared().currentAppleEvent
        let openedAtLogin = event?.eventID == kAEOpenApplication
            && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        if !openedAtLogin { model.requestWindow() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        model.requestWindow()
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard model.needsFlush || mx.needsShutDown else { return .terminateNow }
        Task {
            await mx.shutDown()
            if model.needsFlush { await model.flush() }
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

/// 菜单栏图标一直存在，因此由它负责响应“打开窗口”的请求。
private struct MenuBarIcon: View {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Image(systemName: "computermouse.fill")
            .accessibilityLabel("LogicMouse")
            .onChange(of: model.windowRequests, initial: true) { _, count in
                guard count > 0 else { return }
                NSApp.setActivationPolicy(.regular)
                openWindow(id: "main")
                NSApp.activate()
            }
    }
}

private struct MenuContent: View {
    let model: AppModel
    let mx: MXModel

    var body: some View {
        if let info = mx.info {
            Text(mx.isConnected ? mx.dpi.map { "\(info.name) · \($0) DPI" } ?? info.name : String(localized: "\(info.name) · 未连接"))
        }
        // 只用 MX 时不提示没有连接 G502 X。
        if mx.info == nil || model.state != .searching { MenuStatus(model: model) }
        Divider()
        Button("打开配置窗口…") { model.requestWindow() }
        Toggle("切换 DPI 或配置时显示提示", isOn: Binding(get: { model.book.showsOverlay }, set: model.setShowsOverlay))
        LoginItemToggle()
        LanguageMenu()
        Divider()
        Button("退出 LogicMouse") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}

private struct LanguageMenu: View {
    var body: some View {
        // 同时写出两种语言，选错了也能找回来。
        Picker(selection: Binding(get: { AppLanguage.current }, set: { AppLanguage.change(to: $0) })) {
            Text("跟随系统").tag(AppLanguage.system)
            Text(verbatim: "简体中文").tag(AppLanguage.chinese)
            Text(verbatim: "English").tag(AppLanguage.english)
        } label: {
            Text(verbatim: "语言 / Language")
        }
    }
}

private struct MenuStatus: View {
    let model: AppModel

    var body: some View {
        switch model.state {
        case .ready(let info):
            Section(model.dpi.map { "\(info.name) · \($0.value) DPI" } ?? info.name) {
                ForEach(model.profiles) { profile in
                    Toggle(model.book.name(of: profile.number), isOn: Binding(
                        get: { profile.number == model.activeProfile },
                        set: { _ in Task { await model.activate(profile.number) } }))
                }
            }
        case .needsPermission: Text("需要“输入监控”权限")
        case .searching: Text("未连接鼠标")
        case .loading: Text("正在读取鼠标…")
        case .failed: Text("无法读取鼠标")
        }
    }
}

private struct LoginItemToggle: View {
    @State private var isOn = SMAppService.mainApp.status == .enabled

    var body: some View {
        Toggle("登录时启动", isOn: $isOn)
            .onChange(of: isOn) { _, enabled in
                let service = SMAppService.mainApp
                guard enabled != (service.status == .enabled) else { return }
                do { try enabled ? service.register() : service.unregister() } catch {
                    NSLog("登录项设置失败：%@", error.localizedDescription)
                }
                isOn = service.status == .enabled
            }
    }
}
