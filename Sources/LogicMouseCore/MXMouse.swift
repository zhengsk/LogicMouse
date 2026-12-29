import Foundation

/// MX Master 3 上可以设置动作的操作。数值会写进设置文件，不能更改。
public enum MXButton: UInt16, CaseIterable, Codable, Sendable, Identifiable {
    /// 实体按键，数值是它在鼠标里的编号。左右键不能接管。
    case middle = 0x0052, back = 0x0053, forward = 0x0056, gesture = 0x00C3, wheelMode = 0x00C4
    /// 按住手势键并向一个方向移动。
    case gestureUp = 0x1001, gestureDown, gestureLeft, gestureRight
    /// 转动拇指滚轮。
    case thumbForward = 0x2001, thumbBackward

    public var id: UInt16 { rawValue }

    public static let physical: [MXButton] = [.middle, .back, .forward, .gesture, .wheelMode]
    public static let gestures: [MXButton] = [.gestureUp, .gestureDown, .gestureLeft, .gestureRight]
    public static let thumbWheel: [MXButton] = [.thumbForward, .thumbBackward]
}

/// 一个实体按键由谁处理。
public enum MXReporting: Sendable, Equatable {
    /// 鼠标自己执行原来的功能。
    case native
    /// 只上报按下和松开。
    case diverted
    /// 按住期间的移动也改为上报，指针停在原处。
    case divertedWithMovement
}

public enum MXEvent: Sendable, Equatable {
    /// 可以开始通信：刚连接，或休眠后重新连上。之前的接管已经失效，需要重新设置。
    case ready
    case disconnected
    /// 当前按住的、已被接管的按键。
    case pressed(Set<MXButton>)
    /// 按住手势键时鼠标的移动，向右、向下为正。
    case moved(dx: Int, dy: Int)
    /// 拇指滚轮被接管后的转动量，符号表示方向。
    case thumbWheel(Int)
}

public struct MXInfo: Sendable, Equatable {
    public let name: String
    public let dpiRange: ClosedRange<Int>
    public let dpiStep: Int

    public init(name: String, dpiRange: ClosedRange<Int>, dpiStep: Int) {
        self.name = name
        self.dpiRange = dpiRange
        self.dpiStep = dpiStep
    }
}

/// 蓝牙连接的 MX Master 3。它不能保存按键设置，只能由软件接管按键后代为执行。
/// 所有改动都是临时的，鼠标关机或断开后恢复原状。
public actor MXMouse {
    private enum Feature: UInt16, CaseIterable {
        case name = 0x0005, controls = 0x1B04, dpi = 0x2201, wireless = 0x1D4B, thumbWheel = 0x2150
    }

    private nonisolated let queue = DispatchSerialQueue(label: "LogicMouse.mx")
    public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private let transport = HIDPPTransport(vendorID: MouseDevice.vendorID, productID: 0xB023)
    private var features: [Feature: UInt8] = [:]

    public init() {}

    /// 开始监听。只能调用一次。
    public func start() throws -> AsyncStream<MXEvent> {
        try transport.start()
        let (stream, continuation) = AsyncStream<MXEvent>.makeStream()
        let source = transport.events
        Task {
            for await event in source {
                switch event {
                case .connected: continuation.yield(.ready)
                case .disconnected:
                    self.features = [:]
                    continuation.yield(.disconnected)
                case .notification(let feature, let function, let p):
                    if let mapped = self.translate(feature, function, p) { continuation.yield(mapped) }
                }
            }
        }
        return stream
    }

    private func translate(_ feature: UInt8, _ function: UInt8, _ p: [UInt8]) -> MXEvent? {
        if feature == features[.controls], function == 1 { return .moved(dx: Self.signed(p, 0), dy: Self.signed(p, 2)) }
        guard function == 0 else { return nil }
        if feature == features[.thumbWheel] { return .thumbWheel(Self.signed(p, 0)) }
        if feature == features[.controls] { return .pressed(Self.pressedButtons(p)) }
        // 第二个字节为 1 表示鼠标的设置已丢失，需要软件重新配置。
        if feature == features[.wireless], p[1] == 1 { return .ready }
        return nil
    }

    /// 最多同时上报 4 个按键，每个 2 字节，0 表示没有。
    static func pressedButtons(_ p: [UInt8]) -> Set<MXButton> {
        let ids = stride(from: 0, to: 8, by: 2).map { UInt16(p[$0]) << 8 | UInt16(p[$0 + 1]) }
        return Set(MXButton.physical.filter { ids.contains($0.rawValue) })
    }

    static func signed(_ p: [UInt8], _ i: Int) -> Int { Int(Int16(bitPattern: UInt16(p[i]) << 8 | UInt16(p[i + 1]))) }

    /// 全部请求都可以安全重发。
    private func request(_ index: UInt8, _ function: UInt8, _ p: [UInt8] = []) throws -> [UInt8] {
        do { return try transport.request(feature: index, function: function, p) } catch MouseError.timeout {
            return try transport.request(feature: index, function: function, p)
        }
    }

    private func call(_ feature: Feature, _ function: UInt8, _ p: [UInt8] = []) throws -> [UInt8] {
        guard let index = features[feature] else { throw MouseError.notConnected }
        return try request(index, function, p)
    }

    public func identify() throws -> MXInfo {
        for feature in Feature.allCases {
            let id = feature.rawValue
            let index = try request(0, 0, [UInt8(id >> 8), UInt8(id & 0xFF)])[0]
            guard index != 0 else { throw MouseError.unsupported(String(localized: "缺少功能 0x\(String(id, radix: 16))")) }
            features[feature] = index
        }
        let length = Int(try call(.name, 0)[0])
        var name: [UInt8] = []
        while name.count < length { name += try call(.name, 1, [UInt8(name.count)]) }
        guard let dpi = DPIRange(reply: try call(.dpi, 1, [0])) else { throw MouseError.unsupported(String(localized: "无法读取 DPI 范围")) }
        return MXInfo(name: String(decoding: name.prefix(length), as: UTF8.self).replacing("Wireless Mouse ", with: ""),
                      dpiRange: dpi.range, dpiStep: dpi.step)
    }

    /// 改变一个实体按键的处理方式。
    public func setReporting(_ button: MXButton, _ reporting: MXReporting) throws {
        // 位 0、4 是接管和上报移动的目标状态，位 1、5 表示要改这两项；不设置“永久”位。
        let flags: UInt8 = switch reporting {
        case .native: 0b10_0010
        case .diverted: 0b10_0011
        case .divertedWithMovement: 0b11_0011
        }
        _ = try call(.controls, 3, [UInt8(button.rawValue >> 8), UInt8(button.rawValue & 0xFF), flags])
    }

    public func reporting(_ button: MXButton) throws -> MXReporting {
        let flags = try call(.controls, 2, [UInt8(button.rawValue >> 8), UInt8(button.rawValue & 0xFF)])[2]
        return flags & 1 == 0 ? .native : flags & 0b1_0000 == 0 ? .diverted : .divertedWithMovement
    }

    /// 接管或交还拇指滚轮。
    public func setThumbWheelDiverted(_ diverted: Bool) throws { _ = try call(.thumbWheel, 2, [diverted ? 1 : 0, 0]) }

    public func isThumbWheelDiverted() throws -> Bool { try call(.thumbWheel, 1)[0] != 0 }

    /// 当前 DPI 和鼠标的出厂 DPI。
    public func dpi() throws -> (current: Int, factory: Int) {
        let r = try call(.dpi, 2, [0])
        return (Int(r[1]) << 8 | Int(r[2]), Int(r[3]) << 8 | Int(r[4]))
    }

    public func setDPI(_ value: Int) throws {
        _ = try call(.dpi, 3, [0, UInt8(value >> 8), UInt8(value & 0xFF)])
    }
}

/// 0x2201 功能 1 的回复：若干 DPI 值，或“最小值、步进、最大值”。
struct DPIRange: Equatable {
    let range: ClosedRange<Int>
    let step: Int

    init?(reply r: [UInt8]) {
        let words = stride(from: 1, to: 15, by: 2).map { Int(r[$0]) << 8 | Int(r[$0 + 1]) }.prefix { $0 != 0 }
        // 0xE000 以上的是步进。
        let values = words.filter { $0 < 0xE000 }
        guard let low = values.min(), let high = values.max(), low < high else { return nil }
        range = low...high
        step = max(words.first { $0 >= 0xE000 }.map { $0 - 0xE000 } ?? 50, 1)
    }
}
