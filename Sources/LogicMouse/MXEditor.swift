import LogicMouseCore
import SwiftUI

extension MXButton {
    var name: String {
        switch self {
        case .middle: String(localized: "滚轮按下")
        case .back: String(localized: "侧键（后）")
        case .forward: String(localized: "侧键（前）")
        case .gesture: String(localized: "拇指手势键")
        case .wheelMode: String(localized: "滚轮模式键")
        case .gestureUp: String(localized: "按住拇指键向上移")
        case .gestureDown: String(localized: "按住拇指键向下移")
        case .gestureLeft: String(localized: "按住拇指键向左移")
        case .gestureRight: String(localized: "按住拇指键向右移")
        case .thumbForward: String(localized: "拇指滚轮向前")
        case .thumbBackward: String(localized: "拇指滚轮向后")
        }
    }

    init?(spot: Int) { self.init(rawValue: UInt16(clamping: spot)) }

    /// 在鼠标图上的位置。手势都属于拇指手势键。
    var spot: Int { Int(Self.gestures.contains(self) ? Self.gesture.rawValue : rawValue) }
}

private extension MXAction? {
    var title: String {
        switch self {
        case .binding(.unset): String(localized: "无动作")
        case .binding(let binding): ActionCatalog.title(for: binding)
        case .software(let action): action.title
        case .doubleTap(let modifiers): ActionCatalog.doubleTapTitle(modifiers)
        case nil: String(localized: "鼠标默认功能")
        }
    }

    var symbol: String {
        switch self {
        case .binding(.unset): "nosign"
        case .binding(let binding): ActionCatalog.symbol(for: binding)
        case .software(let action): action.symbol
        case .doubleTap: "keyboard"
        case nil: "computermouse"
        }
    }

    var binding: ButtonBinding? {
        if case .binding(let binding) = self { binding } else { nil }
    }
}

struct MXEditor: View {
    let model: MXModel
    let info: MXInfo

    var body: some View {
        NavigationSplitView {
            MXSidebar(model: model)
                .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 280)
        } detail: {
            MXDetail(model: model, info: info)
        }
        .navigationTitle(info.name)
        .toolbar { ToolbarItem(placement: .primaryAction) { MXStatus(model: model) } }
    }
}

struct MXDetail: View {
    let model: MXModel
    let info: MXInfo

    var body: some View {
        VStack(spacing: 0) {
            if !model.canPostEvents { AccessibilityBanner() }
            HStack(spacing: 0) {
                MXLibrary(model: model)
                    .frame(width: 300)
                Divider()
                VStack(spacing: 0) {
                    if MXModel.showsGestures {
                        GesturePicker(model: model)
                            .opacity(model.selectedButton.spot == MXButton.gesture.spot ? 1 : 0)
                            .disabled(model.selectedButton.spot != MXButton.gesture.spot)
                            .padding(.top, 14)
                    }
                    MouseMap(art: .mxMaster3, callouts: callouts, selected: model.selectedButton.spot,
                             select: { if let button = MXButton(spot: $0) { model.selectedButton = button } },
                             drop: { payload, spot in
                                 if let button = MXButton(spot: spot) { model.set(.binding(ButtonBinding(bytes: payload.bytes)), for: button) }
                             })
                        .padding(16)
                    MXDPIBar(model: model, info: info)
                        .padding(.horizontal, 24)
                        .padding(.bottom, 14)
                    Text("由 LogicMouse 代为执行，需要让它留在菜单栏。退出后按键恢复原来的功能。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.bottom, 14)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var callouts: [Callout] {
        (MXButton.physical + (MXModel.showsGestures ? MXButton.thumbWheel : [])).map { button in
            let action = model.profile[button]
            let hasGestures = button == .gesture && model.profile.usesGestures
            let title = !hasGestures ? action.title : action == nil ? String(localized: "手势") : String(localized: "\(action.title) + 手势")
            return Callout(id: button.spot, tag: "", name: button.name, action: title, symbol: action.symbol,
                           isSet: action != nil || hasGestures, isCustom: action != nil || hasGestures)
        }
    }
}

/// 选择设置拇指键的点按，还是按住后向某个方向移动。已经设置的方向带圆点。
private struct GesturePicker: View {
    let model: MXModel

    var body: some View {
        VStack(spacing: 8) {
            Picker("手势", selection: Binding(get: { model.selectedButton }, set: { model.selectedButton = $0 })) {
                Text("点按").tag(MXButton.gesture)
                ForEach(MXButton.gestures) { button in
                    // 分段按钮只显示文字，不显示图标。
                    Text(verbatim: Self.direction(button) + (model.profile[button] == nil ? "" : " •"))
                        .tag(button)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 420)
            HStack(spacing: 10) {
                Text(hint).foregroundStyle(.secondary)
                if !model.profile.usesGestures {
                    Button("使用推荐手势", action: model.useSuggestedGestures)
                        .help("向上：调度中心，向下：应用程序窗口，向左、向右：切换桌面")
                }
            }
            .font(.caption)
            .controlSize(.small)
            .frame(height: 20)
        }
    }

    private var hint: LocalizedStringKey {
        switch model.selectedButton {
        case .gestureUp, .gestureDown, .gestureLeft, .gestureRight:
            model.profile[model.selectedButton] == nil ? "先在左侧为这个方向选一个动作" : "按住拇指键不放，把鼠标往这个方向推一下，再松开"
        default:
            model.profile.usesGestures ? "按一下拇指键，松开时执行" : "拇指键还能再设四个手势：按住它，往某个方向推一下鼠标"
        }
    }

    private static func direction(_ button: MXButton) -> String {
        switch button {
        case .gestureUp: String(localized: "向上")
        case .gestureDown: String(localized: "向下")
        case .gestureLeft: String(localized: "向左")
        default: String(localized: "向右")
        }
    }
}

private struct MXStatus: View {
    let model: MXModel

    var body: some View {
        if let problem = model.problem {
            Label(problem, systemImage: "exclamationmark.triangle.fill")
                .labelStyle(.titleAndIcon)
                .foregroundStyle(.red)
                .lineLimit(1)
                .help(problem)
        } else {
            Label(model.isConnected ? "已连接" : "未连接", systemImage: model.isConnected ? "checkmark.circle" : "moon.zzz")
                .labelStyle(.titleAndIcon)
                .foregroundStyle(.secondary)
                .help(model.isConnected ? "设置会立即生效" : "鼠标在休眠或已关闭，设置会在重新连上后生效")
        }
    }
}

/// 没有“辅助功能”权限时无法发送快捷键，按键保持原来的功能。
private struct AccessibilityBanner: View {
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "hand.raised").font(.title3).foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("需要“辅助功能”权限").fontWeight(.semibold)
                Text("MX Master 3 的按键由软件代为执行，macOS 要求有此权限才能发送快捷键。授权之前，按键保持原来的功能。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("打开系统设置", action: EventPoster.openAccessSettings)
                .buttonStyle(.borderedProminent)
        }
        .padding(12)
        .background(.orange.opacity(0.12))
    }
}

struct MXSidebar: View {
    let model: MXModel

    var body: some View {
        // 列表用空字符串代表默认配置。
        List(selection: Binding(get: { model.selectedApp ?? "" }, set: { model.selectedApp = $0.flatMap { $0.isEmpty ? nil : $0 } })) {
            Section("配置") {
                Label("默认", systemImage: "computermouse").tag("")
            }
            if !model.settings.apps.isEmpty {
                Section("切换到应用时") {
                    ForEach(model.settings.apps) { app in
                        Label { Text(app.name) } icon: { AppIcon(path: app.path, size: 18) }
                            .tag(app.bundleID)
                            .contextMenu { Button("删除这套配置") { model.removeApp(app.bundleID) } }
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            HStack {
                Button("为应用添加配置…", systemImage: "plus") {
                    if let app = AppChooser.choose(profile: 0) { model.addApp(app) }
                }
                Spacer()
                if let selected = model.selectedApp {
                    Button("删除这套配置", systemImage: "trash") { model.removeApp(selected) }
                        .labelStyle(.iconOnly)
                        .help("删除这套配置")
                }
            }
            .buttonStyle(.borderless)
            .padding(12)
        }
    }
}

private struct MXLibrary: View {
    private enum Tab { case actions, custom }

    let model: MXModel
    @State private var tab = Tab.actions

    var body: some View {
        let button = model.selectedButton
        let action = model.profile[button]
        let shortcut = action.binding.flatMap(ActionCatalog.shortcutText)
        VStack(alignment: .leading, spacing: 0) {
            CurrentAction(button: button.name, title: action.title, symbol: action.symbol, shortcut: shortcut,
                          canClear: action != .binding(.unset), canReset: action != nil,
                          clear: { model.set(.binding(.unset), for: button) }, reset: { model.set(nil, for: button) })
                .padding(14)
            Divider()
            Picker("动作类型", selection: $tab) {
                Text("动作").tag(Tab.actions)
                Text("自定义").tag(Tab.custom)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            switch tab {
            case .actions:
                ActionList(categories: ActionCatalog.softwareCategories, selected: action.binding) { model.set(.binding($0), for: button) }
            case .custom:
                CustomActions(shortcutNote: "由 LogicMouse 发送，需要让它留在菜单栏。",
                              bind: { model.set(.binding($0), for: button) },
                              bindDoubleTap: { model.set(.doubleTap($0), for: button) }, bindAction: { model.set(.software($0), for: button) })
            }
        }
    }
}

private struct MXDPIBar: View {
    let model: MXModel
    let info: MXInfo
    /// 拖动时先显示新值，松开后才写入。
    @State private var dragging: Double?

    var body: some View {
        let value = model.settings.dpi(for: model.selectedApp) ?? model.dpi ?? info.dpiRange.lowerBound
        HStack(spacing: 12) {
            Text(verbatim: "DPI")
            Slider(value: Binding(get: { dragging ?? Double(value) }, set: { dragging = $0 }),
                   in: Double(info.dpiRange.lowerBound)...Double(info.dpiRange.upperBound)) { isEditing in
                if !isEditing { commit() }
            }
            .accessibilityLabel("DPI")
            Text(verbatim: "\(snapped(dragging ?? Double(value)))")
                .monospacedDigit()
                .frame(width: 44, alignment: .trailing)
            Button(model.selectedApp == nil ? "恢复默认" : "沿用默认配置") { model.setDPI(nil) }
                .controlSize(.small)
                .disabled(model.profile.dpi == nil)
        }
        .onChange(of: model.selectedApp) { dragging = nil }
    }

    private func snapped(_ raw: Double) -> Int { Int((raw / Double(info.dpiStep)).rounded()) * info.dpiStep }

    private func commit() {
        if let dragging { model.setDPI(snapped(dragging)) }
        dragging = nil
    }
}
