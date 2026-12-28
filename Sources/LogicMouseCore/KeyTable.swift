/// USB HID 键码、macOS 虚拟键码和显示名称的对照表。
public struct KeyInfo: Sendable, Hashable {
    public let usage: UInt8
    public let virtualKey: UInt16
    public let name: String
}

public enum KeyTable {
    public static let all: [KeyInfo] = {
        func k(_ usage: UInt8, _ vk: UInt16, _ name: String) -> KeyInfo {
            KeyInfo(usage: usage, virtualKey: vk, name: name)
        }
        return [
            k(0x04, 0, "A"), k(0x05, 11, "B"), k(0x06, 8, "C"), k(0x07, 2, "D"), k(0x08, 14, "E"),
            k(0x09, 3, "F"), k(0x0A, 5, "G"), k(0x0B, 4, "H"), k(0x0C, 34, "I"), k(0x0D, 38, "J"),
            k(0x0E, 40, "K"), k(0x0F, 37, "L"), k(0x10, 46, "M"), k(0x11, 45, "N"), k(0x12, 31, "O"),
            k(0x13, 35, "P"), k(0x14, 12, "Q"), k(0x15, 15, "R"), k(0x16, 1, "S"), k(0x17, 17, "T"),
            k(0x18, 32, "U"), k(0x19, 9, "V"), k(0x1A, 13, "W"), k(0x1B, 7, "X"), k(0x1C, 16, "Y"),
            k(0x1D, 6, "Z"),
            k(0x1E, 18, "1"), k(0x1F, 19, "2"), k(0x20, 20, "3"), k(0x21, 21, "4"), k(0x22, 23, "5"),
            k(0x23, 22, "6"), k(0x24, 26, "7"), k(0x25, 28, "8"), k(0x26, 25, "9"), k(0x27, 29, "0"),
            k(0x28, 36, "↩"), k(0x29, 53, "⎋"), k(0x2A, 51, "⌫"), k(0x2B, 48, "⇥"), k(0x2C, 49, String(localized: "空格")),
            k(0x2D, 27, "-"), k(0x2E, 24, "="), k(0x2F, 33, "["), k(0x30, 30, "]"), k(0x31, 42, "\\"),
            k(0x33, 41, ";"), k(0x34, 39, "'"), k(0x35, 50, "`"), k(0x36, 43, ","), k(0x37, 47, "."),
            k(0x38, 44, "/"),
            k(0x3A, 122, "F1"), k(0x3B, 120, "F2"), k(0x3C, 99, "F3"), k(0x3D, 118, "F4"),
            k(0x3E, 96, "F5"), k(0x3F, 97, "F6"), k(0x40, 98, "F7"), k(0x41, 100, "F8"),
            k(0x42, 101, "F9"), k(0x43, 109, "F10"), k(0x44, 103, "F11"), k(0x45, 111, "F12"),
            k(0x4A, 115, "↖"), k(0x4B, 116, "⇞"), k(0x4C, 117, "⌦"), k(0x4D, 119, "↘"), k(0x4E, 121, "⇟"),
            k(0x4F, 124, "→"), k(0x50, 123, "←"), k(0x51, 125, "↓"), k(0x52, 126, "↑"),
            k(0x68, 105, "F13"), k(0x69, 107, "F14"), k(0x6A, 113, "F15"), k(0x6B, 106, "F16"),
            k(0x6C, 64, "F17"), k(0x6D, 79, "F18"), k(0x6E, 80, "F19"), k(0x6F, 90, "F20"),
        ]
    }()

    private static let byUsage = Dictionary(uniqueKeysWithValues: all.map { ($0.usage, $0) })
    private static let byVirtualKey = Dictionary(uniqueKeysWithValues: all.map { ($0.virtualKey, $0) })

    public static func key(usage: UInt8) -> KeyInfo? { byUsage[usage] }
    public static func key(virtualKey: UInt16) -> KeyInfo? { byVirtualKey[virtualKey] }
}

/// USB HID 键盘修饰键位（左右两侧各占一位）。
public struct KeyModifiers: OptionSet, Hashable, Sendable, Codable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }

    public static let control = KeyModifiers(rawValue: 0x01)
    public static let shift = KeyModifiers(rawValue: 0x02)
    public static let option = KeyModifiers(rawValue: 0x04)
    public static let command = KeyModifiers(rawValue: 0x08)

    /// 把右侧修饰键并到左侧，便于显示和比较。
    public var normalized: KeyModifiers { KeyModifiers(rawValue: (rawValue | rawValue >> 4) & 0x0F) }

    public var symbols: String {
        let m = normalized
        return (m.contains(.control) ? "⌃" : "") + (m.contains(.option) ? "⌥" : "")
            + (m.contains(.shift) ? "⇧" : "") + (m.contains(.command) ? "⌘" : "")
    }
}
