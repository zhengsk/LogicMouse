import Foundation

/// 宏的一步。按键和点击都是“按下再松开”。
public struct MacroStep: Codable, Hashable, Sendable, Identifiable {
    public enum Kind: Codable, Hashable, Sendable {
        case key(KeyModifiers, UInt8)
        case click(KeyModifiers, UInt16)
        case consumer(UInt16)
        case delay(Int)
    }

    public let id: UUID
    public var kind: Kind

    public init(_ kind: Kind, id: UUID = UUID()) {
        self.kind = kind
        self.id = id
    }

    public var isDelay: Bool {
        if case .delay = kind { true } else { false }
    }

    /// 把动作库里的动作变成一步；鼠标自己的功能（换 DPI 等）不能放进宏。
    /// 标签不能省略：`.consumer` 在 `Kind` 里也有，省略后下面会调用自己，无限递归。
    public init?(binding: ButtonBinding) {
        switch binding {
        case .keyboard(let mods, let key): self.init(.key(mods, key))
        case .mouse(let mask): self.init(.click([], mask))
        case .consumer(let usage): self.init(.consumer(usage))
        default: return nil
        }
    }

    private var binding: ButtonBinding? {
        switch kind {
        case .key(let mods, let key): .keyboard(mods, key)
        case .click(_, let mask): .mouse(mask)
        case .consumer(let usage): .consumer(usage)
        case .delay: nil
        }
    }

    public var title: String {
        switch kind {
        case .click(let mods, let mask): mods.symbols + ActionCatalog.title(for: .mouse(mask))
        case .delay(let ms): String(localized: "等待 \(ms) 毫秒")
        default: binding.map(ActionCatalog.title(for:)) ?? ""
        }
    }

    /// 按键的组合键写法，例如 ⌘C；其他步骤为 nil。
    public var shortcut: String? { binding.flatMap(ActionCatalog.shortcutText(for:)) }
    public var symbol: String { binding.map(ActionCatalog.symbol(for:)) ?? "clock" }
}

public struct Macro: Codable, Hashable, Sendable, Identifiable {
    public enum Mode: String, Codable, Sendable, CaseIterable {
        case once, whileHeld
    }

    public let id: UUID
    public var name: String
    public var mode: Mode
    /// 两步之间自动插入的停顿（毫秒）。
    public var gap: Int
    public var steps: [MacroStep]
    /// 存放这个宏的扇区。每个宏独占一个扇区，修改时互不影响。
    public let page: UInt8

    public init(name: String, page: UInt8, mode: Mode = .once, gap: Int = 30, steps: [MacroStep] = [], id: UUID = UUID()) {
        self.id = id
        self.name = name
        self.page = page
        self.mode = mode
        self.gap = gap
        self.steps = steps
    }

    public var binding: ButtonBinding { .macro(page: page, offset: 0) }

    /// 一行概括，例如“⌘A → ⌘C”。
    public var summary: String {
        steps.filter { !$0.isDelay }.map { $0.shortcut ?? $0.title }.joined(separator: " → ")
    }

    /// 执行一遍大约需要的毫秒数。
    public var duration: Int {
        zip(steps, steps.dropFirst().map(Optional.some) + [nil]).reduce(0) { total, pair in
            if case .delay(let ms) = pair.0.kind { return total + ms }
            guard let next = pair.1, !next.isDelay else { return total }
            return total + gap
        }
    }

    // MARK: 编译成鼠标指令

    private enum Op {
        static let repeatWhileHeld: UInt8 = 0x02, end: UInt8 = 0xFF
        static let delay: UInt8 = 0x40, buttonDown: UInt8 = 0x41, buttonUp: UInt8 = 0x42
        static let keyDown: UInt8 = 0x43, keyUp: UInt8 = 0x44, consumerDown: UInt8 = 0x45, consumerUp: UInt8 = 0x46
    }

    /// 扇区末尾两字节是校验和。
    public static let capacity = OnboardProfile.sectorSize - 2
    /// 重复执行时的最小间隔，避免按键事件把系统淹没。
    public static let minimumRepeatGap = 10

    public var program: [UInt8] {
        func word(_ value: Int) -> [UInt8] {
            let v = UInt16(clamping: value)
            return [UInt8(v >> 8), UInt8(v & 0xFF)]
        }
        var out: [UInt8] = []
        for (index, step) in steps.enumerated() {
            switch step.kind {
            case .key(let mods, let key):
                out += [Op.keyDown, mods.rawValue, key, Op.keyUp, mods.rawValue, key]
            case .click(let mods, let mask):
                if !mods.isEmpty { out += [Op.keyDown, mods.rawValue, 0] }
                out += [Op.buttonDown] + word(Int(mask)) + [Op.buttonUp] + word(Int(mask))
                if !mods.isEmpty { out += [Op.keyUp, mods.rawValue, 0] }
            case .consumer(let usage):
                out += [Op.consumerDown] + word(Int(usage)) + [Op.consumerUp] + word(Int(usage))
            case .delay(let ms):
                out += [Op.delay] + word(max(ms, 1))
            }
            // 手动加的等待会取代自动停顿。
            let next = index + 1 < steps.count ? steps[index + 1] : nil
            if let next, gap > 0, !step.isDelay, !next.isDelay { out += [Op.delay] + word(gap) }
        }
        if mode == .whileHeld {
            if steps.last?.isDelay == false { out += [Op.delay] + word(max(gap, Self.minimumRepeatGap)) }
            out.append(Op.repeatWhileHeld)
        }
        out.append(Op.end)
        return out
    }

    /// 返回不能写入的原因；可以写入时为 nil。
    public var problem: String? {
        if !steps.contains(where: { !$0.isDelay }) { return String(localized: "至少需要一个按键或点击。") }
        if program.count > Self.capacity { return String(localized: "步骤太多，超出了一个宏的存储空间。") }
        return nil
    }

    /// 可直接写入鼠标的扇区内容。
    public func sector() throws -> [UInt8] {
        if let problem { throw MouseError.invalidProfile(problem) }
        let code = program
        return CRC16.sealed(code + [UInt8](repeating: 0xFF, count: OnboardProfile.sectorSize - code.count))
    }
}

/// 全部宏。名称和步骤保存在电脑上，编译后的内容保存在鼠标里。
public struct MacroLibrary: Codable, Hashable, Sendable {
    /// 0 号是目录，1…5 号是配置，其余留给宏。
    public static let pages: ClosedRange<UInt8> = 6...15

    public private(set) var macros: [Macro] = []
    public init() {}

    /// 没有被占用的扇区。按键还指向的扇区也要避开，那里可能是其他软件写入的宏。
    public func freePage(avoiding bindings: Set<ButtonBinding> = []) -> UInt8? {
        let used = Set(macros.map(\.page) + bindings.compactMap { if case .macro(let page, _) = $0 { page } else { nil } })
        return Self.pages.first { !used.contains($0) }
    }

    public func macro(for binding: ButtonBinding) -> Macro? { macros.first { $0.binding == binding } }

    public mutating func save(_ macro: Macro) {
        if let i = macros.firstIndex(where: { $0.id == macro.id }) { macros[i] = macro } else { macros.append(macro) }
    }

    public mutating func remove(_ id: Macro.ID) { macros.removeAll { $0.id == id } }

    public mutating func remove(pages: Set<Int>) { macros.removeAll { pages.contains(Int($0.page)) } }
}

/// 新建宏时可选的起点。
public struct MacroTemplate: Identifiable, Sendable {
    public let name: String
    public let symbol: String
    public let mode: Macro.Mode
    public let gap: Int
    public let kinds: [MacroStep.Kind]
    public var id: String { name }

    public func macro(page: UInt8) -> Macro {
        Macro(name: name, page: page, mode: mode, gap: gap, steps: kinds.map { MacroStep($0) })
    }

    public static let all: [MacroTemplate] = [
        .init(name: String(localized: "全选并复制"), symbol: "doc.on.doc", mode: .once, gap: 50, kinds: [.key(.command, 0x04), .key(.command, 0x06)]),
        .init(name: String(localized: "双击选词并复制"), symbol: "text.cursor", mode: .once, gap: 50,
              kinds: [.click([], 1), .click([], 1), .delay(120), .key(.command, 0x06)]),
        .init(name: String(localized: "粘贴并回车"), symbol: "return", mode: .once, gap: 80, kinds: [.key(.command, 0x19), .key([], 0x28)]),
        .init(name: String(localized: "按住连点左键"), symbol: "cursorarrow.click.2", mode: .whileHeld, gap: 60, kinds: [.click([], 1)]),
    ]
}

extension Macro {
    /// 连按两下修饰键。
    public static func doubleTap(_ modifiers: KeyModifiers, page: UInt8) -> Macro {
        // 间隔太短时，有的软件识别不出是两下。
        Macro(name: ActionCatalog.doubleTapTitle(modifiers), page: page, gap: 80,
              steps: [MacroStep(.key(modifiers, 0)), MacroStep(.key(modifiers, 0))])
    }

    /// 执行的内容是否相同，不比较名称和存放位置。
    public func isEquivalent(to other: Macro) -> Bool { program == other.program }
}

public enum MacroText {
    private static let shifted: [Character: Character] = [
        "!": "1", "@": "2", "#": "3", "$": "4", "%": "5", "^": "6", "&": "7", "*": "8", "(": "9", ")": "0",
        "_": "-", "+": "=", "{": "[", "}": "]", "|": "\\", ":": ";", "\"": "'", "~": "`", "<": ",", ">": ".", "?": "/",
    ]
    private static let named: [Character: UInt8] = [" ": 0x2C, "\n": 0x28, "\t": 0x2B]
    private static let byName = Dictionary(uniqueKeysWithValues: KeyTable.all.map { ($0.name, $0.usage) })

    /// 按美式键盘布局把英文、数字和符号拆成逐个按键；含有打不出的字符时返回 nil。
    public static func steps(for text: String) -> [MacroStep]? {
        var steps: [MacroStep] = []
        for character in text {
            if let usage = named[character] {
                steps.append(MacroStep(.key([], usage)))
                continue
            }
            let base = shifted[character] ?? character
            let needsShift = shifted[character] != nil || (character.isASCII && character.isUppercase)
            guard base.isASCII, let usage = byName[base.uppercased()] else { return nil }
            steps.append(MacroStep(.key(needsShift ? .shift : [], usage)))
        }
        return steps
    }
}
