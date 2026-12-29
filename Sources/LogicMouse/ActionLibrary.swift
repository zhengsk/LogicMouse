import LogicMouseCore
import SwiftUI

/// 左侧面板：选中按键的当前动作，以及可以换成的动作。
struct ActionLibrary: View {
    private enum Tab { case actions, macros, custom }

    let model: AppModel
    let button: PhysicalButton
    let layer: Layer
    let binding: ButtonBinding
    @State private var tab = Tab.actions
    @State private var editing: MacroDraft?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CurrentAction(button: "\(button.tag) \(button.name)", title: model.title(for: binding), symbol: model.symbol(for: binding), shortcut: shortcut,
                          canClear: binding != .unset, canReset: binding != button.factoryBinding(in: layer),
                          editMacro: currentMacro.map { macro in { edit(macro) } },
                          clear: { model.bind(.unset) }, reset: { model.bind(button.factoryBinding(in: layer)) })
                .padding(14)
            Divider()
            Picker("动作类型", selection: $tab) {
                Text("动作").tag(Tab.actions)
                Text("宏").tag(Tab.macros)
                Text("自定义").tag(Tab.custom)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            switch tab {
            case .actions: ActionList(selected: binding) { model.bind($0) }
            case .macros:
                MacroList(macros: model.macros.macros, selected: binding, choose: { model.bind($0.binding) }, edit: edit, create: create)
            case .custom: CustomActions(bind: { model.bind($0) }, bindDoubleTap: { model.bindDoubleTap($0) }, bindAction: { model.bind($0) })
            }
        }
        .sheet(item: $editing) { draft in
            MacroEditor(draft: draft, useCount: model.useCount(of: draft.macro),
                        bindTarget: binding == draft.macro.binding ? nil : button.tag,
                        save: { model.save($0, bind: $1) }, delete: { model.delete($0) })
        }
    }

    private var currentMacro: Macro? { model.macros.macro(for: binding) }

    private func edit(_ macro: Macro) { editing = MacroDraft(macro: macro, isNew: false) }

    private func create(_ template: MacroTemplate?) {
        if let macro = model.newMacro(template) { editing = MacroDraft(macro: macro, isNew: true) }
    }

    /// 软件动作背后的触发键是内部实现，不展示。
    private var shortcut: String? {
        model.actions.action(for: binding) == nil ? ActionCatalog.shortcutText(for: binding) : nil
    }
}

struct CurrentAction: View {
    let button: String
    let title: String
    let symbol: String
    let shortcut: String?
    let canClear: Bool
    let canReset: Bool
    var editMacro: (() -> Void)?
    let clear: () -> Void
    let reset: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.title3)
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(.tint, in: .rect(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: button).font(.caption).foregroundStyle(.secondary)
                    Text(title).font(.title3.bold()).lineLimit(1).help(title)
                }
                Spacer(minLength: 0)
                KeyCap(text: shortcut == title ? nil : shortcut)
            }
            HStack {
                if let editMacro { Button("编辑宏…", action: editMacro) }
                Button("恢复默认", action: reset).disabled(!canReset)
                Button("清除", action: clear).disabled(!canClear)
            }
            .controlSize(.small)
        }
    }
}

// MARK: 动作

struct ActionList: View {
    var categories = ActionCatalog.categories
    let selected: ButtonBinding?
    let choose: (ButtonBinding) -> Void
    @State private var search = ""

    var body: some View {
        let results = ActionCatalog.search(search, in: categories)
        TextField("搜索动作或快捷键", text: $search)
            .textFieldStyle(.roundedBorder)
            .padding(.horizontal, 14)
            .padding(.bottom, 10)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                ForEach(results) { category in
                    CategorySection(category: category, selected: selected, choose: choose)
                }
                if results.isEmpty { ContentUnavailableView.search(text: search) }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 14)
        }
    }
}

private struct CategorySection: View {
    let category: ActionCategory
    let selected: ButtonBinding?
    let choose: (ButtonBinding) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(category.title)
                .font(.caption.bold())
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.bottom, 3)
            ForEach(category.actions) { action in
                LibraryRow(title: action.title, symbol: action.symbol, binding: action.binding, isSelected: action.binding == selected) {
                    choose(action.binding)
                } accessory: {
                    Text(ActionCatalog.shortcutText(for: action.binding) ?? "").font(.caption).opacity(0.6)
                }
            }
        }
    }
}

/// 动作库里的一行：点按即设置，也可以拖到按键上。
private struct LibraryRow<Accessory: View>: View {
    let title: String
    var detail: String?
    let symbol: String
    let binding: ButtonBinding
    let isSelected: Bool
    let choose: () -> Void
    @ViewBuilder let accessory: Accessory
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: symbol).frame(width: 20).foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.tint))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).lineLimit(1)
                    if let detail { Text(detail).font(.caption).opacity(0.65).lineLimit(1) }
                }
                Spacer(minLength: 4)
            }
            .contentShape(.rect)
            // 用点按手势而不是 Button：macOS 上按钮会吞掉拖动。
            .onTapGesture(perform: choose)
            .draggable(BindingPayload(bytes: binding.bytes))
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction(.default, choose)
            accessory
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .foregroundStyle(isSelected ? .white : .primary)
        .background(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary.opacity(isHovered ? 0.8 : 0)), in: .rect(cornerRadius: 7))
        .onHover { isHovered = $0 }
    }
}

// MARK: 宏

private struct MacroList: View {
    let macros: [Macro]
    let selected: ButtonBinding
    let choose: (Macro) -> Void
    let edit: (Macro) -> Void
    let create: (MacroTemplate?) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 1) {
                ForEach(macros) { macro in
                    LibraryRow(title: macro.name, detail: macro.summary, symbol: macro.mode == .once ? "list.bullet.rectangle" : "repeat",
                               binding: macro.binding, isSelected: macro.binding == selected) {
                        choose(macro)
                    } accessory: {
                        Button("编辑“\(macro.name)”", systemImage: "pencil") { edit(macro) }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                            .foregroundStyle(macro.binding == selected ? .white : .secondary)
                    }
                }
                Text(macros.isEmpty ? "从这些开始" : "新建")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                    .padding(EdgeInsets(top: macros.isEmpty ? 4 : 14, leading: 8, bottom: 3, trailing: 8))
                NewMacroRow(title: String(localized: "空白宏"), symbol: "plus") { create(nil) }
                ForEach(MacroTemplate.all) { template in
                    NewMacroRow(title: template.name, symbol: template.symbol) { create(template) }
                }
                Text("宏保存在鼠标里，退出本软件也能用。最多 \(MacroLibrary.pages.count) 个。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(8)
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 14)
        }
    }
}

private struct NewMacroRow: View {
    let title: String
    let symbol: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol).frame(width: 20).foregroundStyle(.tint)
                Text(title)
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .background(.quaternary.opacity(isHovered ? 0.8 : 0), in: .rect(cornerRadius: 7))
        .onHover { isHovered = $0 }
    }
}

// MARK: 自定义动作

struct CustomActions: View {
    private enum Prompt: Identifiable {
        case url, shortcut, shell
        var id: Self { self }
    }

    /// 快捷键下方的说明。
    var shortcutNote: LocalizedStringKey = "保存在鼠标里，退出本软件也能用。"
    let bind: (ButtonBinding) -> Void
    let bindDoubleTap: (KeyModifiers) -> Void
    let bindAction: (SoftwareAction) -> Void
    @State private var prompt: Prompt?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("快捷键").font(.caption.bold()).foregroundStyle(.secondary)
                ShortcutRecorder(onRecord: bind, onDoubleTap: bindDoubleTap)
                Text(shortcutNote)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("打开或运行").font(.caption.bold()).foregroundStyle(.secondary).padding(.top, 12)
                CustomButton(title: "打开应用…", symbol: "app.badge", action: chooseApp)
                CustomButton(title: "打开网址…", symbol: "link") { prompt = .url }
                CustomButton(title: "运行快捷指令…", symbol: "square.stack.3d.up") { prompt = .shortcut }
                CustomButton(title: "运行终端命令…", symbol: "terminal") { prompt = .shell }
                Text("由 LogicMouse 执行，需要让它留在菜单栏。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .controlSize(.large)
            .padding(.horizontal, 14)
            .padding(.bottom, 14)
        }
        .sheet(item: $prompt) { kind in
            switch kind {
            case .url: TextPrompt(title: "打开网址", placeholder: "https://example.com") { bindAction(.openURL(Self.normalized($0))) }
            case .shortcut: TextPrompt(title: "运行快捷指令", placeholder: "快捷指令的名称") { bindAction(.runShortcut($0)) }
            case .shell: TextPrompt(title: "运行终端命令", placeholder: "例如：open ~/Downloads") { bindAction(.shell($0)) }
            }
        }
    }

    private static func normalized(_ url: String) -> String { url.contains(":") ? url : "https://" + url }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(filePath: "/Applications")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        bindAction(.openApp(path: url.path))
    }
}

private struct CustomButton: View {
    let title: LocalizedStringKey
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct TextPrompt: View {
    let title: LocalizedStringKey
    let placeholder: LocalizedStringKey
    var initial = ""
    var note: String?
    /// 返回不能使用的原因；可以使用时为 nil。
    var validate: (String) -> String? = { _ in nil }
    let onSubmit: (String) -> Void
    @State private var text = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let problem = validate(value)
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.headline)
            TextField(placeholder, text: $text).frame(width: 360)
            if let hint = problem ?? note {
                Text(hint).font(.caption).foregroundStyle(problem == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red))
            }
            HStack {
                Spacer()
                Button("取消", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("确定") {
                    onSubmit(value)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(value.isEmpty || problem != nil)
            }
        }
        .padding(20)
        .onAppear { text = initial }
    }
}
