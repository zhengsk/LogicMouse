import Foundation

/// 鼠标固件做不到、需要菜单栏程序代为执行的动作。
/// 鼠标只发出一个没人会用的组合键（如 ⌃⌥⌘F13），由程序监听后执行。
public enum SoftwareAction: Codable, Hashable, Sendable {
    case openApp(path: String)
    case openURL(String)
    case runShortcut(String)
    case shell(String)

    public var title: String {
        switch self {
        case .openApp(let path): String(localized: "打开 ") + URL(filePath: path).deletingPathExtension().lastPathComponent
        case .openURL(let url): String(localized: "打开 ") + url
        case .runShortcut(let name): String(localized: "快捷指令：") + name
        case .shell(let command): String(localized: "命令：") + command
        }
    }

    public var symbol: String {
        switch self {
        case .openApp: "app.badge"
        case .openURL: "link"
        case .runShortcut: "square.stack.3d.up"
        case .shell: "terminal"
        }
    }
}

public struct Trigger: Codable, Hashable, Sendable {
    public let modifiers: KeyModifiers
    public let usage: UInt8

    public var binding: ButtonBinding { .keyboard(modifiers, usage) }

    /// 避开 F14 和 F15：macOS 把它们当作亮度键。
    public static let pool: [Trigger] = {
        let combos: [KeyModifiers] = [
            [.control, .option, .command], [.control, .option, .shift, .command],
            [.control, .option, .shift], [.control, .shift, .command], [.option, .shift, .command],
        ]
        let keys: [UInt8] = [0x68, 0x6B, 0x6C, 0x6D, 0x6E, 0x6F]
        return combos.flatMap { mods in keys.map { Trigger(modifiers: mods, usage: $0) } }
    }()
}

/// 触发键与软件动作的对应表。
public struct SoftwareActionTable: Codable, Hashable, Sendable {
    public struct Entry: Codable, Hashable, Sendable {
        public let trigger: Trigger
        public let action: SoftwareAction
    }

    public private(set) var entries: [Entry] = []
    public init() {}

    public func action(for binding: ButtonBinding) -> SoftwareAction? {
        entries.first { $0.trigger.binding == binding }?.action
    }

    /// 为动作分配触发键：相同动作复用，否则取一个没有被任何按键占用的。
    public mutating func assign(_ action: SoftwareAction, inUse: Set<ButtonBinding>) -> Trigger? {
        if let existing = entries.first(where: { $0.action == action }) { return existing.trigger }
        guard let free = Trigger.pool.first(where: { !inUse.contains($0.binding) }) else { return nil }
        entries.removeAll { $0.trigger == free }
        entries.append(Entry(trigger: free, action: action))
        return free
    }

    public mutating func prune(keeping inUse: Set<ButtonBinding>) {
        entries.removeAll { !inUse.contains($0.trigger.binding) }
    }
}
