public enum Layer: Int, CaseIterable, Sendable, Identifiable {
    case normal, gShift
    public var id: Int { rawValue }
}

/// 一套板载配置。底层保留完整的原始扇区，只改动认识的字段。
public struct OnboardProfile: Hashable, Sendable {
    public static let sectorSize = 255
    public static let dpiStageCount = 5
    public static let bindingSlots = 16

    public private(set) var raw: [UInt8]

    /// 扇区长度或校验和不对时返回 nil。
    public init?(sector: [UInt8]) {
        guard sector.count == Self.sectorSize, CRC16.isValid(sector) else { return nil }
        raw = sector
    }

    /// 可直接写入鼠标的内容，已更新校验和。
    public var sector: [UInt8] { CRC16.sealed(raw) }

    // MARK: 回报率（字段单位是毫秒）

    public var reportInterval: Int {
        get { Int(raw[0]) }
        set { raw[0] = UInt8(clamping: newValue) }
    }

    // MARK: DPI

    public var defaultDPIIndex: Int {
        get { Int(raw[1]) }
        set { raw[1] = UInt8(clamping: newValue) }
    }

    public var shiftDPIIndex: Int {
        get { Int(raw[2]) }
        set { raw[2] = UInt8(clamping: newValue) }
    }

    public subscript(dpiStage stage: Int) -> Int {
        get { Int(raw[3 + stage * 2]) | Int(raw[4 + stage * 2]) << 8 }
        set {
            let value = UInt16(clamping: newValue)
            raw[3 + stage * 2] = UInt8(value & 0xFF)
            raw[4 + stage * 2] = UInt8(value >> 8)
        }
    }

    // MARK: 按键

    public subscript(layer: Layer, button: Int) -> ButtonBinding {
        get {
            let o = Self.offset(layer, button)
            return ButtonBinding(bytes: Array(raw[o..<o + 4]))
        }
        set {
            let o = Self.offset(layer, button)
            raw.replaceSubrange(o..<o + 4, with: newValue.bytes)
        }
    }

    private static func offset(_ layer: Layer, _ button: Int) -> Int {
        precondition((0..<bindingSlots).contains(button))
        return (layer == .normal ? 0x20 : 0x60) + button * 4
    }

    public var allBindings: [ButtonBinding] {
        Layer.allCases.flatMap { layer in (0..<Self.bindingSlots).map { self[layer, $0] } }
    }

    /// 写入前的检查：普通层必须留一个左键，否则鼠标就没法点击了。
    public var hasLeftClick: Bool {
        (0..<Self.bindingSlots).contains { self[.normal, $0] == .leftClick }
    }
}

/// CRC-16/CCITT-FALSE，大端存放在扇区末尾两字节。
public enum CRC16 {
    public static func checksum(_ bytes: some Sequence<UInt8>) -> UInt16 {
        var crc: UInt16 = 0xFFFF
        for byte in bytes {
            crc ^= UInt16(byte) << 8
            for _ in 0..<8 { crc = crc & 0x8000 != 0 ? crc << 1 ^ 0x1021 : crc << 1 }
        }
        return crc
    }

    public static func isValid(_ sector: [UInt8]) -> Bool {
        guard sector.count > 2 else { return false }
        return sealed(sector) == sector
    }

    public static func sealed(_ sector: [UInt8]) -> [UInt8] {
        let crc = checksum(sector.dropLast(2))
        return sector.dropLast(2) + [UInt8(crc >> 8), UInt8(crc & 0xFF)]
    }
}

/// 0 号扇区：列出每套配置所在扇区以及是否启用。
public struct ProfileDirectory: Hashable, Sendable {
    public struct Entry: Hashable, Sendable {
        public let sector: UInt16
        public let enabled: Bool
    }

    public private(set) var raw: [UInt8]

    public init(sector: [UInt8]) { raw = sector }

    public func entries(limit: Int) -> [Entry] {
        var result: [Entry] = []
        for i in 0..<limit where raw.count >= i * 4 + 4 {
            let address = UInt16(raw[i * 4]) << 8 | UInt16(raw[i * 4 + 1])
            // 0x01xx 是只读的出厂配置，0xFFFF 是列表结尾。
            guard address != 0xFFFF, address != 0, address < 0x0100 else { break }
            result.append(Entry(sector: address, enabled: raw[i * 4 + 2] == 1))
        }
        return result
    }

    public mutating func setEnabled(_ enabled: Bool, at index: Int) {
        raw[index * 4 + 2] = enabled ? 1 : 0
        raw = CRC16.sealed(raw)
    }
}
