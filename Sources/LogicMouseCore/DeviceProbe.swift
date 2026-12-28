import Foundation
import IOKit.hid

/// 只读检测：收集一只罗技设备的型号和内存格式，用来判断能否支持。
/// 报告要公开贴出来，因此不读取用户的配置和宏（可能含有输入过的文字），也不包含序列号。
public struct DeviceProbe {
    /// 检测时允许发出的全部请求。都是读取，写入类请求在这里无法表达。
    enum Call: Hashable {
        case ping, featureIndex(UInt16)
        case featureCount, featureID(UInt8)
        case nameLength, name(offset: UInt8)
        case dpiSensorCount, dpiList
        case reportRates
        case controlCount, controlInfo(UInt8)
        case onboardDescription, onboardMode
        case readFactory(profile: UInt8, offset: UInt16)

        /// 所属功能的编号；nil 表示固定在 0 号位置的根功能。
        var feature: UInt16? {
            switch self {
            case .ping, .featureIndex: nil
            case .featureCount, .featureID: 0x0001
            case .nameLength, .name: 0x0005
            case .dpiSensorCount, .dpiList: 0x2201
            case .reportRates: 0x8060
            case .controlCount, .controlInfo: 0x1B04
            case .onboardDescription, .onboardMode, .readFactory: 0x8100
            }
        }

        var function: UInt8 {
            switch self {
            case .featureIndex, .featureCount, .nameLength, .dpiSensorCount, .reportRates, .controlCount, .onboardDescription: 0
            case .ping, .featureID, .name, .dpiList, .controlInfo: 1
            case .onboardMode: 2
            case .readFactory: 5
            }
        }

        var parameters: [UInt8] {
            switch self {
            case .ping: [0, 0, 0x5A]
            case .featureIndex(let id): [UInt8(id >> 8), UInt8(id & 0xFF)]
            case .featureID(let index), .controlInfo(let index): [index]
            case .name(let offset): [offset]
            case .dpiList: [0]
            // 0x01xx 是只读区里的出厂配置。
            case .readFactory(let profile, let offset): [0x01, profile, UInt8(offset >> 8), UInt8(offset & 0xFF)]
            default: []
            }
        }
    }

    typealias Request = (_ index: UInt8, _ function: UInt8, _ parameters: [UInt8]) throws -> [UInt8]

    private let productID: Int
    private let send: Request
    private var indexes: [UInt16: UInt8] = [:]
    var lines: [String] = []

    init(productID: Int, send: @escaping Request) {
        self.productID = productID
        self.send = send
    }

    // MARK: 请求

    /// 设备拒绝或没有这个功能时返回 nil；断开、超时等则抛出，结束检测。
    private mutating func ask(_ call: Call) throws -> [UInt8]? {
        var index: UInt8 = 0
        if let feature = call.feature {
            guard let known = try locate(feature) else { return nil }
            index = known
        }
        do {
            return try send(index, call.function, call.parameters)
        } catch MouseError.timeout {
            return try send(index, call.function, call.parameters)
        } catch MouseError.protocolError {
            return nil
        }
    }

    private mutating func locate(_ feature: UInt16) throws -> UInt8? {
        if let known = indexes[feature] { return known == 0 ? nil : known }
        let index = try ask(.featureIndex(feature))?[0] ?? 0
        indexes[feature] = index
        return index == 0 ? nil : index
    }

    // MARK: 报告

    mutating func run() throws {
        guard let version = try ask(.ping) else {
            lines.append("HID++ 2.0: 不支持 / not supported")
            return
        }
        lines.append("HID++: \(version[0]).\(version[1])")
        if let name = try readName() { lines.append("名称 / Name: \(name)") }

        let features = try readFeatures()
        lines.append("功能 / Features (\(features.count)):")
        for start in stride(from: 0, to: features.count, by: 8) {
            let row = features[start..<min(start + 8, features.count)]
            lines.append("  " + row.map { "\(Self.hex($0.id)):v\($0.version)" }.joined(separator: " "))
        }

        if let count = try ask(.dpiSensorCount), let list = try ask(.dpiList) {
            lines.append("DPI 0x2201: sensors \(count[0]), list \(Self.hex(list))")
        }
        if let rates = try ask(.reportRates) { lines.append("回报率 / Report rate 0x8060: \(Self.hex([rates[0]]))") }

        if let count = try ask(.controlCount)?[0] {
            lines.append("可接管的按键 / Controls 0x1B04 (\(count)): 编号 id, 默认动作 task, 标志 flags")
            for index in 0..<count {
                guard let r = try ask(.controlInfo(index)) else { continue }
                lines.append("  id \(Self.hex([r[0], r[1]])) task \(Self.hex([r[2], r[3]])) flags \(Self.hex([r[8], r[4]]))")
            }
        }

        let onboard = try ask(.onboardDescription).map(OnboardDescription.init)
        if let onboard {
            lines.append("板载内存 / Onboard 0x8100: \(Self.hex(onboard.raw))")
            lines.append("  profile format \(onboard.profileFormat), macro format \(onboard.macroFormat), "
                + "profiles \(onboard.profileCount), factory \(onboard.factoryProfileCount), buttons \(onboard.buttonCount), "
                + "sectors \(onboard.sectorCount) x \(onboard.sectorSize) bytes")
            if let mode = try ask(.onboardMode) { lines.append("  mode \(mode[0])") }
            for number in 0..<min(onboard.factoryProfileCount, 3) {
                let profile = UInt8(number + 1)
                guard let data = try readFactory(profile, size: onboard.sectorSize) else {
                    lines.append("出厂配置 / Factory profile \(profile): 无法读取 / unreadable")
                    continue
                }
                lines.append("出厂配置 / Factory profile \(profile):")
                for start in stride(from: 0, to: data.count, by: 32) {
                    lines.append("  " + Self.hex(Array(data[start..<min(start + 32, data.count)])))
                }
            }
        }

        let differences = Self.differences(productID: productID, features: Set(features.map(\.id)), onboard: onboard)
        lines.append("与 G502 X 对比 / Compared with G502 X:")
        lines += differences.isEmpty ? ["  完全相同，已支持 / identical, supported"] : differences.map { "  - " + $0 }
    }

    private mutating func readName() throws -> String? {
        guard let length = try ask(.nameLength).map({ Int($0[0]) }) else { return nil }
        var name: [UInt8] = []
        while name.count < length {
            guard let part = try ask(.name(offset: UInt8(name.count))) else { return nil }
            name += part
        }
        return String(decoding: name.prefix(length), as: UTF8.self)
    }

    private mutating func readFeatures() throws -> [(id: UInt16, version: UInt8)] {
        guard let count = try ask(.featureCount)?[0], count > 0 else { return [] }
        var result: [(id: UInt16, version: UInt8)] = []
        for index in 1...count {
            guard let r = try ask(.featureID(index)) else { continue }
            result.append((UInt16(r[0]) << 8 | UInt16(r[1]), r[3]))
        }
        return result
    }

    private mutating func readFactory(_ profile: UInt8, size: Int) throws -> [UInt8]? {
        guard (16...1024).contains(size) else { return nil }
        var data: [UInt8] = []
        while data.count < size {
            let offset = min(data.count, size - 16)
            guard let chunk = try ask(.readFactory(profile: profile, offset: UInt16(offset))) else { return nil }
            data += chunk[(data.count - offset)...]
        }
        return data
    }

    /// 与已支持的 G502 X 有哪些不同。
    static func differences(productID: Int, features: Set<UInt16>, onboard: OnboardDescription?) -> [String] {
        var result: [String] = []
        if productID != MouseDevice.productID { result.append("产品编号 / product ID \(hex(UInt16(productID))), 应为 / expected \(hex(UInt16(MouseDevice.productID)))") }
        for feature in MouseDevice.Feature.allCases where !features.contains(feature.rawValue) {
            result.append("缺少功能 / missing feature 0x\(hex(feature.rawValue))")
        }
        guard let onboard else { return result }
        let expected = OnboardDescription.supported
        for (name, actual, wanted) in [
            ("profile format", onboard.profileFormat, expected.profileFormat),
            ("buttons", onboard.buttonCount, expected.buttonCount),
            ("sector size", onboard.sectorSize, expected.sectorSize),
        ] where actual != wanted {
            result.append("\(name) \(actual), 应为 / expected \(wanted)")
        }
        return result
    }

    private static func hex(_ value: UInt16) -> String { String(format: "%04x", value) }
    private static func hex(_ bytes: [UInt8]) -> String { bytes.map { String(format: "%02x", $0) }.joined() }
}

// MARK: 查找设备

extension DeviceProbe {
    private struct Candidate {
        var name = ""
        var transport = ""
        var hasHIDPP = false
    }

    public struct Report: Sendable, Equatable {
        public let text: String
        /// 至少读到了一只设备的信息，值得提交。
        public let isUseful: Bool
    }

    /// 检测所有已连接的罗技设备。
    public static func report() async -> Report {
        await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async { done.resume(returning: makeReport()) }
        }
    }

    private static func makeReport() -> Report {
        let found = candidates().sorted { $0.key < $1.key }
        guard !found.isEmpty else { return Report(text: "没有找到罗技设备 / No Logitech device found", isUseful: false) }
        var isUseful = false
        let sections = found.map { productID, candidate in
            // 蓝牙名称可能被用户改过（例如带姓名），不写进报告。
            let name = candidate.transport == "USB" ? "  \(candidate.name)" : ""
            let title = "\(candidate.transport) 046d:\(hex(UInt16(productID)))\(name)"
            let (lines, answered) = detail(productID, candidate)
            if answered { isUseful = true }
            return ([title] + lines).joined(separator: "\n")
        }
        return Report(text: sections.joined(separator: "\n\n"), isUseful: isUseful)
    }

    private static func detail(_ productID: Int, _ candidate: Candidate) -> (lines: [String], answered: Bool) {
        if candidate.name.localizedCaseInsensitiveContains("receiver") {
            return (["无线接收器，请改用 USB 线或蓝牙连接鼠标 / Wireless receiver. Connect the mouse with a USB cable or Bluetooth instead"], false)
        }
        guard candidate.hasHIDPP else { return (["没有 HID++ 接口 / No HID++ interface"], false) }

        let transport = HIDPPTransport(vendorID: MouseDevice.vendorID, productID: productID)
        var probe = DeviceProbe(productID: productID) { try transport.request(feature: $0, function: $1, $2) }
        defer { transport.stop() }
        do {
            try transport.start()
            let deadline = Date.now + 2
            while !transport.isConnected, .now < deadline { usleep(20_000) }
            try probe.run()
            return (probe.lines, true)
        } catch MouseError.notPermitted {
            probe.lines.append("没有“输入监控”权限，请在系统设置中为运行检测的程序（例如“终端”）打开 / "
                + "No permission. Turn on Input Monitoring for the app running this check (such as Terminal) in System Settings")
        } catch {
            probe.lines.append("检测中断 / Stopped: \(error.localizedDescription)")
        }
        return (probe.lines, !probe.indexes.isEmpty)
    }

    /// 按产品编号归并，一只设备通常有多个接口。
    private static func candidates() -> [Int: Candidate] {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatching(manager, [kIOHIDVendorIDKey: MouseDevice.vendorID] as CFDictionary)
        let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> ?? []
        var result: [Int: Candidate] = [:]
        for device in devices {
            guard let id = IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? Int else { continue }
            var candidate = result[id] ?? Candidate()
            if let name = IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String { candidate.name = name }
            candidate.transport = IOHIDDeviceGetProperty(device, kIOHIDTransportKey as CFString) as? String ?? ""
            let usages = IOHIDDeviceGetProperty(device, kIOHIDDeviceUsagePairsKey as CFString) as? [[String: Int]] ?? []
            if HIDPPTransport.interfaces.contains(where: { interface in
                usages.contains { $0[kIOHIDDeviceUsagePageKey] == interface.usagePage && $0[kIOHIDDeviceUsageKey] == interface.usage }
            }) {
                candidate.hasHIDPP = true
            }
            result[id] = candidate
        }
        return result
    }
}
