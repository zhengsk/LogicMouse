import Foundation

public struct CatalogAction: Identifiable, Hashable, Sendable {
    public let title: String
    public let symbol: String
    public let binding: ButtonBinding
    public var id: [UInt8] { binding.bytes }
}

public struct ActionCategory: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let actions: [CatalogAction]
}

public enum ActionCatalog {
    private static func key(_ title: String.LocalizationValue, _ symbol: String, _ mods: KeyModifiers, _ usage: UInt8) -> CatalogAction {
        .init(title: String(localized: title), symbol: symbol, binding: .keyboard(mods, usage))
    }
    private static func media(_ title: String.LocalizationValue, _ symbol: String, _ usage: UInt16) -> CatalogAction {
        .init(title: String(localized: title), symbol: symbol, binding: .consumer(usage))
    }
    private static func fn(_ title: String.LocalizationValue, _ symbol: String, _ f: DeviceFunction) -> CatalogAction {
        .init(title: String(localized: title), symbol: symbol, binding: .function(f))
    }
    private static func click(_ title: String.LocalizationValue, _ symbol: String, _ mask: UInt16) -> CatalogAction {
        .init(title: String(localized: title), symbol: symbol, binding: .mouse(mask))
    }

    public static let categories: [ActionCategory] = [
        .init(id: "edit", title: String(localized: "编辑"), actions: [
            key("复制", "doc.on.doc", .command, 0x06),
            key("粘贴", "doc.on.clipboard", .command, 0x19),
            key("剪切", "scissors", .command, 0x1B),
            key("撤销", "arrow.uturn.backward", .command, 0x1D),
            key("重做", "arrow.uturn.forward", [.command, .shift], 0x1D),
            key("全选", "selection.pin.in.out", .command, 0x04),
            key("保存", "square.and.arrow.down", .command, 0x16),
            key("查找", "magnifyingglass", .command, 0x09),
            key("回车", "return", [], 0x28),
            key("删除", "delete.left", [], 0x2A),
        ]),
        .init(id: "browse", title: String(localized: "浏览"), actions: [
            key("后退", "chevron.backward", .command, 0x2F),
            key("前进", "chevron.forward", .command, 0x30),
            key("新建标签页", "plus.square", .command, 0x17),
            key("关闭标签页", "xmark.square", .command, 0x1A),
            key("恢复关闭的标签页", "arrow.counterclockwise.square", [.command, .shift], 0x17),
            key("上一个标签页", "arrow.left.square", [.control, .shift], 0x2B),
            key("下一个标签页", "arrow.right.square", .control, 0x2B),
            key("刷新", "arrow.clockwise", .command, 0x15),
            key("放大", "plus.magnifyingglass", .command, 0x2E),
            key("缩小", "minus.magnifyingglass", .command, 0x2D),
        ]),
        .init(id: "system", title: String(localized: "系统"), actions: [
            key("调度中心", "rectangle.3.group", .control, 0x52),
            key("应用程序窗口", "macwindow.on.rectangle", .control, 0x51),
            key("左边的桌面", "arrow.left.to.line", .control, 0x50),
            key("右边的桌面", "arrow.right.to.line", .control, 0x4F),
            key("显示桌面", "menubar.dock.rectangle", [], 0x44),
            key("切换应用", "square.on.square", .command, 0x2B),
            key("聚焦搜索", "magnifyingglass.circle", .command, 0x2C),
            key("区域截图", "camera.viewfinder", [.command, .shift], 0x21),
            key("截图工具", "camera.metering.center.weighted", [.command, .shift], 0x22),
            key("锁定屏幕", "lock", [.control, .command], 0x14),
        ]),
        .init(id: "media", title: String(localized: "媒体"), actions: [
            media("播放/暂停", "playpause", 0x00CD),
            media("上一首", "backward.end", 0x00B6),
            media("下一首", "forward.end", 0x00B5),
            media("静音", "speaker.slash", 0x00E2),
            media("降低音量", "speaker.minus", 0x00EA),
            media("提高音量", "speaker.plus", 0x00E9),
            media("降低亮度", "sun.min", 0x0070),
            media("提高亮度", "sun.max", 0x006F),
        ]),
        .init(id: "mouse", title: String(localized: "鼠标"), actions: [
            click("左键点击", "cursorarrow.click", 0x0001),
            click("右键点击", "contextualmenu.and.cursorarrow", 0x0002),
            click("中键点击", "computermouse", 0x0004),
            click("鼠标按键 4（后退）", "4.circle", 0x0008),
            click("鼠标按键 5（前进）", "5.circle", 0x0010),
            fn("向左滚动", "arrow.left", .tiltLeft),
            fn("向右滚动", "arrow.right", .tiltRight),
            fn("向上滚动", "arrow.up", .scrollUp),
            fn("向下滚动", "arrow.down", .scrollDown),
            fn("G-Shift（按住）", "square.2.layers.3d", .gShift),
            fn("提高 DPI", "plus.circle", .dpiUp),
            fn("降低 DPI", "minus.circle", .dpiDown),
            fn("循环切换 DPI", "arrow.triangle.2.circlepath", .dpiCycle),
            fn("恢复默认 DPI", "scope", .dpiDefault),
            fn("瞄准 DPI（按住生效）", "dot.scope", .dpiShift),
            fn("循环切换配置", "person.2.arrow.trianglehead.counterclockwise", .profileCycle),
            fn("下一套配置", "chevron.right.2", .profileNext),
            fn("上一套配置", "chevron.left.2", .profilePrevious),
        ]),
    ]

    /// 能由软件代为执行的动作：去掉只有鼠标固件才能做的。
    public static let softwareCategories: [ActionCategory] = categories.map { category in
        ActionCategory(id: category.id, title: category.title, actions: category.actions.filter {
            guard case .function(let function) = $0.binding else { return true }
            return [.tiltLeft, .tiltRight, .scrollUp, .scrollDown].contains(function)
        })
    }

    /// 按名称或快捷键搜索，空字符串返回全部。
    public static func search(_ text: String, in categories: [ActionCategory] = categories) -> [ActionCategory] {
        let query = text.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return categories }
        return categories.compactMap { category in
            let hits = category.actions.filter {
                $0.title.localizedCaseInsensitiveContains(query)
                    || shortcutText(for: $0.binding)?.localizedCaseInsensitiveContains(query) == true
            }
            return hits.isEmpty ? nil : ActionCategory(id: category.id, title: category.title, actions: hits)
        }
    }

    private static let lookup: [ButtonBinding: CatalogAction] = Dictionary(
        categories.flatMap(\.actions).map { ($0.binding, $0) }, uniquingKeysWith: { first, _ in first })

    public static func action(for binding: ButtonBinding) -> CatalogAction? { lookup[binding] }

    public static func title(for binding: ButtonBinding) -> String {
        if let action = lookup[binding] { return action.title }
        switch binding {
        case .unset: return String(localized: "未设置")
        case .mouse(let mask): return String(localized: "鼠标按键 0x") + String(mask, radix: 16)
        case .keyboard: return shortcutText(for: binding) ?? String(localized: "键盘按键")
        case .consumer(let usage): return String(localized: "媒体键 0x") + String(usage, radix: 16)
        case .function(let f): return String(localized: "设备功能 \(f.rawValue)")
        case .macro: return String(localized: "其他软件写入的宏")
        case .unknown: return String(localized: "其他内容（原样保留）")
        }
    }

    public static func doubleTapTitle(_ modifiers: KeyModifiers) -> String { String(localized: "双击 \(modifiers.symbols)") }

    public static func symbol(for binding: ButtonBinding) -> String {
        if let action = lookup[binding] { return action.symbol }
        return switch binding {
        case .unset: "circle.dashed"
        case .mouse: "computermouse"
        case .keyboard: "keyboard"
        case .consumer: "playpause"
        case .function: "gearshape"
        case .macro: "list.bullet.rectangle"
        case .unknown: "questionmark.circle"
        }
    }

    public static func shortcutText(for binding: ButtonBinding) -> String? {
        guard case .keyboard(let mods, let usage) = binding else { return nil }
        let name = usage == 0 ? "" : KeyTable.key(usage: usage)?.name ?? String(localized: "键码 0x") + String(usage, radix: 16)
        return mods.symbols + name
    }
}
