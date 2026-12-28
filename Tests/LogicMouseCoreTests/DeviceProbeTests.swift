import Testing
@testable import LogicMouseCore

/// 模拟一只 HID++ 2.0 鼠标，并记录收到的全部请求。
private final class FakeMouse {
    var features: [UInt16] = [0x0001, 0x0005, 0x2201, 0x8060, 0x8100, 0x8110]
    var onboard: [UInt8] = [1, 4, 1, 5, 1, 11, 16, 0, 255]
    var name = "Test Mouse"
    /// 处理这么多次请求后断开。
    var disconnectAfter = Int.max
    private(set) var requests: [(feature: UInt16, function: UInt8, parameters: [UInt8])] = []

    func reply(_ index: UInt8, _ function: UInt8, _ p: [UInt8]) throws -> [UInt8] {
        let feature = index == 0 ? 0 : features[Int(index) - 1]
        requests.append((feature, function, p))
        guard requests.count <= disconnectAfter else { throw MouseError.notConnected }
        let r: [UInt8] = switch (feature, function) {
        case (0, 0): [UInt8((features.firstIndex(of: UInt16(p[0]) << 8 | UInt16(p[1])) ?? -1) + 1)]
        case (0, 1): [4, 2, p[2]]
        case (0x0001, 0): [UInt8(features.count)]
        case (0x0001, 1): [UInt8(features[Int(p[0]) - 1] >> 8), UInt8(features[Int(p[0]) - 1] & 0xFF), 0, 3]
        case (0x0005, 0): [UInt8(name.utf8.count)]
        case (0x0005, 1): Array(name.utf8.dropFirst(Int(p[0])).prefix(16))
        case (0x2201, 0): [1]
        case (0x2201, 1): [0, 0, 0x64, 0xE0, 0x32, 0x64, 0]
        case (0x8060, 0): [0x8B]
        case (0x1B04, 0): [2]
        case (0x1B04, 1): [0, 0x52 + p[0], 0, 0x3A, 0x31, 0, 2, 3, 1]
        case (0x8100, 0): onboard
        case (0x8100, 2): [1]
        // 每个字节等于自己的位置，便于检查拼接。
        case (0x8100, 5): (0..<16).map { UInt8((Int(p[2]) << 8 | Int(p[3])) + $0 & 0xFF) }
        default: throw MouseError.protocolError(7)
        }
        return r + [UInt8](repeating: 0, count: 16 - r.count)
    }

    func probe(productID: Int = 0xC099) throws -> [String] {
        var probe = DeviceProbe(productID: productID, send: reply)
        try probe.run()
        return probe.lines
    }
}

@Suite struct DeviceProbeTests {
    @Test func recognizesSupportedMouse() throws {
        let lines = try FakeMouse().probe()
        #expect(lines.contains("名称 / Name: Test Mouse"))
        #expect(lines.last == "  完全相同，已支持 / identical, supported")
    }

    @Test func listsReprogrammableControls() throws {
        let mouse = FakeMouse()
        mouse.features = [0x0001, 0x0005, 0x1B04]
        let lines = try mouse.probe()
        #expect(lines.contains("  id 0052 task 003a flags 0131"))
        #expect(lines.contains("  id 0053 task 003a flags 0131"))
    }

    /// 报告会公开：只能读格式信息和出厂配置，不能碰用户的配置和宏，更不能写入。
    @Test func onlyReadsFactoryData() throws {
        let mouse = FakeMouse()
        mouse.features.append(0x1B04)
        _ = try mouse.probe()
        let allowed: [UInt16: Set<UInt8>] = [0: [0, 1], 0x0001: [0, 1], 0x0005: [0, 1], 0x2201: [0, 1], 0x8060: [0], 0x1B04: [0, 1], 0x8100: [0, 2, 5]]
        for request in mouse.requests {
            #expect(allowed[request.feature]?.contains(request.function) == true)
            if request.feature == 0x8100, request.function == 5 { #expect(request.parameters[0] == 0x01) }
        }
        #expect(mouse.requests.contains { $0.feature == 0x8100 && $0.function == 5 })
    }

    @Test func reportsDifferences() throws {
        let mouse = FakeMouse()
        mouse.features = [0x0001, 0x0005, 0x2202, 0x8061, 0x8100]
        mouse.onboard = [1, 5, 1, 5, 1, 8, 16, 1, 0]
        let text = try mouse.probe(productID: 0xC08B).joined(separator: "\n")
        for part in ["product ID c08b", "0x2201", "0x8060", "0x8110", "profile format 5", "buttons 8", "sector size 256"] {
            #expect(text.contains(part))
        }
    }

    @Test(arguments: [255, 256, 40]) func readsWholeFactoryProfile(size: Int) throws {
        let mouse = FakeMouse()
        mouse.onboard[7...8] = [UInt8(size >> 8), UInt8(size & 0xFF)]
        let lines = try mouse.probe()
        let start = try #require(lines.firstIndex { $0.contains("Factory profile 1") }) + 1
        let hex = lines[start...].prefix { !$0.contains("G502 X") }.map { $0.dropFirst(2) }.joined()
        #expect(hex == (0..<size).map { String(UInt8($0) , radix: 16) }.map { $0.count == 1 ? "0" + $0 : $0 }.joined())
    }

    @Test func handlesMouseWithoutOnboardMemory() throws {
        let mouse = FakeMouse()
        mouse.features = [0x0001, 0x0005]
        #expect(try mouse.probe().contains { $0.contains("missing feature 0x8100") })
    }

    @Test func keepsPartialReportWhenDisconnected() {
        let mouse = FakeMouse()
        mouse.disconnectAfter = 6
        var probe = DeviceProbe(productID: 0xC099, send: mouse.reply)
        #expect(throws: MouseError.notConnected) { try probe.run() }
        #expect(probe.lines.first == "HID++: 4.2")
    }
}
