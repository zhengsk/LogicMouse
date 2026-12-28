/// 板载内存中一个按键的绑定，固定 4 字节。
public enum ButtonBinding: Hashable, Sendable {
    case unset
    case mouse(UInt16)
    case keyboard(KeyModifiers, UInt8)
    case consumer(UInt16)
    case function(DeviceFunction)
    /// 执行鼠标内存里的宏：从第 page 个扇区的第 offset 字节开始。
    case macro(page: UInt8, offset: UInt16)
    /// 本软件不认识的内容。原样保留，不会被改坏。
    case unknown([UInt8])

    public init(bytes b: [UInt8]) {
        precondition(b.count == 4)
        let word = UInt16(b[2]) << 8 | UInt16(b[3])
        switch (b[0], b[1]) {
        case (0xFF, 0xFF) where word == 0xFFFF: self = .unset
        case (0x80, 0x01): self = .mouse(word)
        case (0x80, 0x02): self = .keyboard(KeyModifiers(rawValue: b[2]), b[3])
        case (0x80, 0x03): self = .consumer(word)
        case (0x90, let f) where word == 0 && DeviceFunction(rawValue: f) != nil:
            self = .function(DeviceFunction(rawValue: f)!)
        case (0x00, let page) where page != 0: self = .macro(page: page, offset: word)
        default: self = .unknown(b)
        }
    }

    public var bytes: [UInt8] {
        switch self {
        case .unset: [0xFF, 0xFF, 0xFF, 0xFF]
        case .mouse(let mask): [0x80, 0x01, UInt8(mask >> 8), UInt8(mask & 0xFF)]
        case .keyboard(let mods, let key): [0x80, 0x02, mods.rawValue, key]
        case .consumer(let usage): [0x80, 0x03, UInt8(usage >> 8), UInt8(usage & 0xFF)]
        case .function(let f): [0x90, f.rawValue, 0, 0]
        case .macro(let page, let offset): [0x00, page, UInt8(offset >> 8), UInt8(offset & 0xFF)]
        case .unknown(let raw): raw
        }
    }

    public static let leftClick = ButtonBinding.mouse(0x0001)
}

/// 由鼠标固件自己执行的功能。
public enum DeviceFunction: UInt8, Sendable, Hashable, CaseIterable {
    case tiltLeft = 0x01, tiltRight = 0x02
    case dpiUp = 0x03, dpiDown = 0x04, dpiCycle = 0x05, dpiDefault = 0x06, dpiShift = 0x07
    case profileNext = 0x08, profilePrevious = 0x09, profileCycle = 0x0A
    case gShift = 0x0B
    case scrollDown = 0x10, scrollUp = 0x11
}
