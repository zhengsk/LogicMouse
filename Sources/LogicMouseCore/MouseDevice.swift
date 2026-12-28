import Foundation
import IOKit.hid

public struct MouseInfo: Sendable, Hashable {
    public let name: String
    /// 区分同型号的不同鼠标；读不到时为空。
    public let serial: String
    public let dpiRange: ClosedRange<Int>
    public let dpiStep: Int
    /// 支持的回报间隔（毫秒），从快到慢。
    public let reportIntervals: [Int]
    public let sectorCount: Int
    public let profileLimit: Int

    public init(name: String, serial: String = "", dpiRange: ClosedRange<Int>, dpiStep: Int, reportIntervals: [Int], sectorCount: Int, profileLimit: Int) {
        self.name = name
        self.serial = serial
        self.dpiRange = dpiRange
        self.dpiStep = dpiStep
        self.reportIntervals = reportIntervals
        self.sectorCount = sectorCount
        self.profileLimit = profileLimit
    }
}

public struct StoredProfile: Sendable, Hashable {
    /// 从 1 开始，与鼠标自己的编号一致。
    public let number: Int
    public let sector: UInt16
    public let enabled: Bool
    public let profile: OnboardProfile
    /// 鼠标里的内容校验和不符，`profile` 是代替它的出厂内容。
    public var isDamaged = false
}

public enum MouseEvent: Sendable {
    case connected, disconnected
    case profileChanged(Int)
    case dpiStageChanged(Int)
    /// 当前按住的按键，第 n 位对应板载内存的第 n 个按键。
    case buttons(UInt16)
}

/// 鼠标对自身板载内存的描述（0x8100 功能 0 的回复）。
struct OnboardDescription {
    let raw: [UInt8]
    init(_ reply: [UInt8]) { raw = reply }

    var profileFormat: Int { Int(raw[1]) }
    var macroFormat: Int { Int(raw[2]) }
    var profileCount: Int { Int(raw[3]) }
    var factoryProfileCount: Int { Int(raw[4]) }
    var buttonCount: Int { Int(raw[5]) }
    var sectorCount: Int { Int(raw[6]) }
    var sectorSize: Int { Int(raw[7]) << 8 | Int(raw[8]) }

    /// 本软件能读写的格式。
    static let supported = (profileFormat: 4, buttonCount: 11, sectorSize: OnboardProfile.sectorSize)

    var isCompatible: Bool { (profileFormat, buttonCount, sectorSize) == Self.supported }
}

/// 有线版 G502 X。所有操作在专用串行队列上执行，不占用 Swift 并发线程池。
public actor MouseDevice {
    static let vendorID = 0x046D, productID = 0xC099

    enum Feature: UInt16, CaseIterable {
        case name = 0x0005, dpi = 0x2201, reportRate = 0x8060, onboard = 0x8100, spy = 0x8110
    }

    private nonisolated let queue = DispatchSerialQueue(label: "LogicMouse.device")
    public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private let transport = HIDPPTransport(vendorID: MouseDevice.vendorID, productID: MouseDevice.productID)
    private var features: [Feature: UInt8] = [:]
    private var info: MouseInfo?

    public init() {}

    public nonisolated static var hasPermission: Bool {
        IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
    }

    @discardableResult
    public nonisolated static func requestPermission() -> Bool {
        IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
    }

    /// 开始监听插拔和鼠标事件。只能调用一次。
    public func start() throws -> AsyncStream<MouseEvent> {
        try transport.start()
        let (stream, continuation) = AsyncStream<MouseEvent>.makeStream()
        let source = transport.events
        Task {
            for await event in source {
                switch event {
                case .connected: continuation.yield(.connected)
                case .disconnected:
                    self.forget()
                    continuation.yield(.disconnected)
                case .notification(let feature, let function, let p):
                    if let mapped = self.translate(feature, function, p) { continuation.yield(mapped) }
                }
            }
        }
        return stream
    }

    private func forget() {
        features = [:]
        info = nil
    }

    private func translate(_ feature: UInt8, _ function: UInt8, _ p: [UInt8]) -> MouseEvent? {
        if feature == features[.spy], function == 0 { return .buttons(UInt16(p[0]) << 8 | UInt16(p[1])) }
        if feature == features[.onboard], function == 0 { return .profileChanged(Int(p[1])) }
        if feature == features[.onboard], function == 1 { return .dpiStageChanged(Int(p[0])) }
        return nil
    }

    private func call(_ feature: Feature, _ function: UInt8, _ p: [UInt8] = []) throws -> [UInt8] {
        guard let index = features[feature] else { throw MouseError.notConnected }
        // 写内存的三步（6、7、8）有先后顺序，不能单独重发，由 writeSector 整体重来。
        let repeatable = !(feature == .onboard && (6...8).contains(function))
        return try request(index, function, p, attempts: repeatable ? 3 : 1)
    }

    private func request(_ index: UInt8, _ function: UInt8, _ p: [UInt8], attempts: Int) throws -> [UInt8] {
        for _ in 1..<attempts {
            do { return try transport.request(feature: index, function: function, p) } catch MouseError.timeout {}
        }
        return try transport.request(feature: index, function: function, p)
    }

    /// 识别设备并核对板载内存格式。格式不符就拒绝，避免写坏别的型号。
    public func identify() throws -> MouseInfo {
        for feature in Feature.allCases {
            let id = feature.rawValue
            let index = try request(0, 0, [UInt8(id >> 8), UInt8(id & 0xFF)], attempts: 3)[0]
            guard index != 0 else { throw MouseError.unsupported("缺少功能 0x\(String(id, radix: 16))") }
            features[feature] = index
        }

        let onboard = OnboardDescription(try call(.onboard, 0))
        guard onboard.isCompatible else {
            throw MouseError.unsupported("板载内存格式不符（格式 \(onboard.profileFormat)，\(onboard.buttonCount) 键，扇区 \(onboard.sectorSize) 字节）")
        }

        let length = Int(try call(.name, 0)[0])
        var name: [UInt8] = []
        while name.count < length { name += try call(.name, 1, [UInt8(name.count)]) }

        let (range, step) = try readDPIRange()
        let rates = try call(.reportRate, 0)[0]
        let info = MouseInfo(
            name: String(decoding: name.prefix(length), as: UTF8.self),
            serial: transport.serialNumber ?? "",
            dpiRange: range, dpiStep: step,
            reportIntervals: (0..<8).filter { rates & (1 << $0) != 0 }.map { $0 + 1 },
            sectorCount: onboard.sectorCount, profileLimit: onboard.profileCount)
        self.info = info
        return info
    }

    private func readDPIRange() throws -> (ClosedRange<Int>, Int) {
        let r = try call(.dpi, 1, [0])
        let words = stride(from: 1, to: 15, by: 2).map { Int(r[$0]) << 8 | Int(r[$0 + 1]) }.prefix { $0 != 0 }
        let steps = words.filter { $0 >= 0xE000 }.map { $0 - 0xE000 }
        let values = words.filter { $0 < 0xE000 }
        guard let low = values.min(), let high = values.max(), low < high else {
            throw MouseError.unsupported("无法读取 DPI 范围")
        }
        return (low...high, max(steps.first ?? 50, 1))
    }

    // MARK: 模式与当前配置

    /// true 表示鼠标按板载配置工作；false 表示被驱动软件接管。
    public func isOnboardMode() throws -> Bool { try call(.onboard, 2)[0] == 1 }

    public func enableOnboardMode() throws { _ = try call(.onboard, 1, [1]) }

    public func activeProfile() throws -> Int { Int(try call(.onboard, 4)[1]) }

    /// 重复激活同一套配置会让鼠标重新读取内存，写入后需要这样做。
    public func activate(profile number: Int) throws { _ = try call(.onboard, 3, [0, UInt8(number)]) }

    /// 当前 DPI 档位（从 0 开始）和传感器实际使用的 DPI。
    public func currentDPI() throws -> (stage: Int, dpi: Int) {
        let stage = Int(try call(.onboard, 11)[0])
        let sensor = try call(.dpi, 2, [0])
        return (stage, Int(sensor[1]) << 8 | Int(sensor[2]))
    }

    public func setDPIStage(_ stage: Int) throws { _ = try call(.onboard, 12, [UInt8(stage)]) }

    public func setButtonReporting(_ enabled: Bool) throws { _ = try call(.spy, enabled ? 1 : 2) }

    // MARK: 板载配置

    private var profileLimit: Int { info?.profileLimit ?? 0 }

    public func readProfiles() throws -> [StoredProfile] {
        let entries = ProfileDirectory(sector: try readSector(0)).entries(limit: profileLimit)
        guard !entries.isEmpty else { throw MouseError.unsupported("鼠标里没有可用的板载配置") }
        return try entries.enumerated().map { index, entry in
            let profile = OnboardProfile(sector: try readSector(entry.sector))
            return StoredProfile(number: index + 1, sector: entry.sector, enabled: entry.enabled,
                                 profile: try profile ?? factoryProfile(), isDamaged: profile == nil)
        }
    }

    /// 鼠标只读区里的出厂配置。
    public func factoryProfile() throws -> OnboardProfile {
        // 出厂扇区没有写校验和，补上后再解析。
        guard let profile = OnboardProfile(sector: CRC16.sealed(try readSector(0x0101))) else {
            throw MouseError.invalidProfile("无法读取出厂配置。")
        }
        return profile
    }

    public func write(_ profile: OnboardProfile, number: Int) throws {
        guard profile.hasLeftClick else {
            throw MouseError.invalidProfile("普通层至少要保留一个“左键点击”，否则鼠标将无法点击。")
        }
        let entries = ProfileDirectory(sector: try readSector(0)).entries(limit: profileLimit)
        guard entries.indices.contains(number - 1) else { throw MouseError.invalidProfile("没有第 \(number) 套配置。") }
        try writeSector(entries[number - 1].sector, profile.sector)
    }

    public func setProfile(_ number: Int, enabled: Bool) throws {
        var directory = ProfileDirectory(sector: try readSector(0))
        guard directory.entries(limit: profileLimit).indices.contains(number - 1) else {
            throw MouseError.invalidProfile("没有第 \(number) 套配置。")
        }
        directory.setEnabled(enabled, at: number - 1)
        try writeSector(0, directory.raw)
    }

    // MARK: 扇区读写

    public func readSector(_ sector: UInt16) throws -> [UInt8] {
        let size = OnboardProfile.sectorSize
        var data: [UInt8] = []
        while data.count < size {
            // 每次固定读 16 字节，最后一次往回错开，避免越界。
            let offset = min(data.count, size - 16)
            let chunk = try call(.onboard, 5, Self.address(sector) + Self.address(UInt16(offset)))
            data += chunk[(data.count - offset)...]
        }
        return data
    }

    /// 写入一个宏。只允许写到宏专用的扇区。
    public func write(_ macro: Macro) throws {
        guard let info else { throw MouseError.notConnected }
        guard MacroLibrary.pages.contains(macro.page), Int(macro.page) < info.sectorCount else {
            throw MouseError.invalidProfile("宏的存储位置无效。")
        }
        try writeSector(UInt16(macro.page), try macro.sector())
    }

    /// 写入并回读校验；内容相同时跳过，减少闪存擦写。
    public func writeSector(_ sector: UInt16, _ data: [UInt8]) throws {
        guard data.count == OnboardProfile.sectorSize, CRC16.isValid(data) else {
            throw MouseError.invalidProfile("要写入的内容校验和不正确，已取消。")
        }
        if try readSector(sector) == data { return }

        var lastError: any Error = MouseError.verifyFailed
        for _ in 0..<3 {
            do {
                _ = try call(.onboard, 6, Self.address(sector) + [0, 0] + Self.address(UInt16(data.count)))
                for start in stride(from: 0, to: data.count, by: 16) {
                    let chunk = Array(data[start..<min(start + 16, data.count)])
                    _ = try call(.onboard, 7, chunk)
                }
                _ = try call(.onboard, 8)
                if try readSector(sector) == data { return }
                lastError = MouseError.verifyFailed
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    private static func address(_ value: UInt16) -> [UInt8] { [UInt8(value >> 8), UInt8(value & 0xFF)] }

    // MARK: 备份

    /// `profilesOnly` 只读目录和配置，速度更快。
    public func makeBackup(profilesOnly: Bool = false) throws -> MouseBackup {
        guard let info else { throw MouseError.notConnected }
        var sectors: [Int: String] = [:]
        for sector in 0..<(profilesOnly ? info.profileLimit + 1 : info.sectorCount) {
            let data = try readSector(UInt16(sector))
            // 从未写过的扇区没有合法校验和，不需要备份。
            if CRC16.isValid(data) { sectors[sector] = data.map { String(format: "%02x", $0) }.joined() }
        }
        return MouseBackup(device: info.name, date: .now, sectors: sectors)
    }

    public func restore(_ backup: MouseBackup) throws {
        guard let info, backup.device == info.name else {
            throw MouseError.invalidProfile("这份备份属于另一只鼠标（\(backup.device)）。")
        }
        let sectors = try backup.decoded()
        guard sectors.keys.allSatisfy({ (0..<info.sectorCount).contains($0) }) else {
            throw MouseError.invalidProfile("备份文件里有超出范围的扇区。")
        }
        // 目录（0 号扇区）最后写，中途失败时原有目录仍然可用。
        for (sector, data) in sectors.sorted(by: { $0.key > $1.key }) {
            try writeSector(UInt16(sector), data)
        }
    }
}

public struct MouseBackup: Codable, Sendable, Hashable {
    public let device: String
    public let date: Date
    public let sectors: [Int: String]
    /// 宏的名称和步骤，还原后仍可编辑。
    public var macros: MacroLibrary?

    func decoded() throws -> [Int: [UInt8]] {
        try sectors.mapValues { hex in
            let digits = Array(hex.utf8)
            let bytes = stride(from: 0, to: digits.count - 1, by: 2).compactMap {
                UInt8(String(decoding: digits[$0...$0 + 1], as: UTF8.self), radix: 16)
            }
            guard digits.count == OnboardProfile.sectorSize * 2, CRC16.isValid(bytes) else {
                throw MouseError.invalidProfile("备份文件已损坏。")
            }
            return bytes
        }
    }

    /// 解析备份里的各套配置，跳过损坏的。
    public func profiles() throws -> [StoredProfile] {
        let data = try decoded()
        guard let directory = data[0] else { return [] }
        return ProfileDirectory(sector: directory).entries(limit: 5).enumerated().compactMap { index, entry in
            guard let sector = data[Int(entry.sector)], let profile = OnboardProfile(sector: sector) else { return nil }
            return StoredProfile(number: index + 1, sector: entry.sector, enabled: entry.enabled, profile: profile)
        }
    }

    public static func load(from url: URL) throws -> MouseBackup {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(MouseBackup.self, from: Data(contentsOf: url))
    }

    public func save(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(to: url, options: .atomic)
    }
}
