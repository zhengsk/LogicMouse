import Foundation
import IOKit.hid

public enum MouseError: LocalizedError, Sendable, Equatable {
    case notConnected, notPermitted, timeout
    /// 锁屏或输入密码时，系统暂时禁止访问带键盘功能的设备。
    case blockedBySystem
    case ioFailure(Int32)
    case protocolError(UInt8)
    case unsupported(String)
    case verifyFailed
    case invalidProfile(String)

    public var errorDescription: String? {
        switch self {
        case .notConnected: String(localized: "没有找到鼠标，请检查 USB 连接。")
        case .notPermitted: String(localized: "没有“输入监控”权限，无法与鼠标通信。")
        case .timeout: String(localized: "鼠标没有响应。")
        case .blockedBySystem: String(localized: "锁屏或输入密码时系统不允许访问鼠标，稍后会自动重试。")
        case .ioFailure(let code): String(localized: "USB 通信失败（0x\(String(UInt32(bitPattern: code), radix: 16))）。")
        case .protocolError(let code): String(localized: "鼠标拒绝了请求（错误 \(code)）。")
        case .unsupported(let reason): String(localized: "不支持这只鼠标：\(reason)")
        case .verifyFailed: String(localized: "写入后回读的内容不一致。")
        case .invalidProfile(let reason): reason
        }
    }
}

public enum TransportEvent: Sendable {
    case connected, disconnected
    case notification(feature: UInt8, function: UInt8, parameters: [UInt8])
}

/// 与鼠标收发 HID++ 2.0 长报文（20 字节）。
/// HID 回调在 `hidQueue` 上执行；`request` 会阻塞调用线程，不能在 `hidQueue` 或主线程上调用。
final class HIDPPTransport: @unchecked Sendable {
    /// HID++ 长报文所在的接口：前者用于 USB，后者用于蓝牙。
    static let interfaces = [(usagePage: 0xFF00, usage: 0x0002), (usagePage: 0xFF43, usage: 0x0202)]
    private static let reportID: UInt8 = 0x11
    /// 直接连接（USB 线或蓝牙）的设备编号；接收器下的设备是 1…6，暂不支持。
    private static let directIndex: UInt8 = 0xFF

    /// G502 X 偶尔（约千分之一）会丢失 USB 控制传输的完成状态：报文已处理、回复也已送达，
    /// 但 IOHIDDeviceSetReport 要等 5 秒才返回超时，期间的下一笔请求也被推迟。
    /// 被推迟的那一笔有时根本没有发出去。因此以鼠标的回复为准，状态超时后再等一小会儿，
    /// 仍没有回复就报 timeout，由上层决定能否重发。
    private static let replyDeadline = 8.0
    private static let graceAfterStall = 0.3

    private let hidQueue = DispatchQueue(label: "LogicMouse.hid")
    private let sendQueue = DispatchQueue(label: "LogicMouse.send", attributes: .concurrent)
    private let manager: IOHIDManager
    private let reply = DispatchSemaphore(value: 0)
    private let stopped = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private let continuation: AsyncStream<TransportEvent>.Continuation
    let events: AsyncStream<TransportEvent>

    // 以下由 lock 保护。
    private var device: IOHIDDevice?
    /// 1…15 轮换，避免把迟到的回复配给后面的请求；0 留给鼠标主动上报的事件。
    private var softwareID: UInt8 = 0
    private var pending: (feature: UInt8, function: UInt8)?
    private var result: Result<[UInt8], MouseError>?

    init(vendorID: Int, productID: Int) {
        (events, continuation) = AsyncStream.makeStream()
        manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatchingMultiple(manager, Self.interfaces.map {
            [
                kIOHIDVendorIDKey: vendorID,
                kIOHIDProductIDKey: productID,
                kIOHIDDeviceUsagePageKey: $0.usagePage,
                kIOHIDDeviceUsageKey: $0.usage,
            ]
        } as CFArray)
    }

    /// 只能调用一次。释放实例前必须先调用 `stop`，否则系统会中止程序。
    func start() throws(MouseError) {
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { context, _, _, device in
            Unmanaged<HIDPPTransport>.fromOpaque(context!).takeUnretainedValue().attached(device)
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { context, _, _, device in
            Unmanaged<HIDPPTransport>.fromOpaque(context!).takeUnretainedValue().detached(device)
        }, context)
        IOHIDManagerRegisterInputReportCallback(manager, { context, _, _, _, id, bytes, length in
            guard id == HIDPPTransport.reportID, length >= 20 else { return }
            let report = Array(UnsafeBufferPointer(start: bytes, count: 20))
            Unmanaged<HIDPPTransport>.fromOpaque(context!).takeUnretainedValue().received(report)
        }, context)
        IOHIDManagerSetDispatchQueue(manager, hidQueue)
        IOHIDManagerSetCancelHandler(manager) { [stopped] in stopped.signal() }
        let status = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerActivate(manager)
        if status == kIOReturnNotPermitted { throw .notPermitted }
        if status != kIOReturnSuccess { throw .ioFailure(status) }
    }

    /// 停止监听并等待回调全部结束。`start` 之后调用，即使它抛出了错误。
    func stop() {
        IOHIDManagerCancel(manager)
        stopped.wait()
    }

    private func attached(_ newDevice: IOHIDDevice) {
        lock.withLock { device = newDevice }
        continuation.yield(.connected)
    }

    private func detached(_ oldDevice: IOHIDDevice) {
        let wasWaiting = lock.withLock {
            guard device == oldDevice else { return false }
            device = nil
            defer { pending = nil }
            if pending != nil { result = .failure(.notConnected) }
            return pending != nil
        }
        if wasWaiting { reply.signal() }
        continuation.yield(.disconnected)
    }

    private func received(_ r: [UInt8]) {
        let isError = r[2] == 0xFF
        let feature = isError ? r[3] : r[2]
        let functionAndID = isError ? r[4] : r[3]

        if !isError, functionAndID & 0x0F == 0 {
            continuation.yield(.notification(feature: feature, function: functionAndID >> 4, parameters: Array(r[4...])))
            return
        }
        let matched = lock.withLock {
            guard let p = pending, p.feature == feature, p.function == functionAndID else { return false }
            pending = nil
            result = isError ? .failure(.protocolError(r[5])) : .success(Array(r[4...]))
            return true
        }
        if matched { reply.signal() }
    }

    var isConnected: Bool { lock.withLock { device != nil } }

    /// USB 序列号，用来区分同型号的不同鼠标。
    var serialNumber: String? {
        lock.withLock { device.flatMap { IOHIDDeviceGetProperty($0, kIOHIDSerialNumberKey as CFString) as? String } }
    }

    /// 调用方必须串行调用。
    func request(feature: UInt8, function: UInt8, _ parameters: [UInt8] = []) throws(MouseError) -> [UInt8] {
        precondition(parameters.count <= 16)
        // 清掉上一次超时后迟到的信号。
        while reply.wait(timeout: .now()) == .success {}
        let (target, functionAndID) = lock.withLock {
            softwareID = softwareID % 15 + 1
            let id = function << 4 | softwareID
            pending = (feature, id)
            result = nil
            return (device, id)
        }
        guard target != nil else { throw .notConnected }

        let report = [Self.reportID, Self.directIndex, feature, functionAndID]
            + parameters + [UInt8](repeating: 0, count: 16 - parameters.count)
        sendQueue.async { self.send(report, feature: feature, functionAndID: functionAndID) }

        _ = reply.wait(timeout: .now() + Self.replyDeadline)
        let outcome = lock.withLock {
            pending = nil
            return result
        }
        guard let outcome else { throw .timeout }
        return try outcome.get()
    }

    private func send(_ report: [UInt8], feature: UInt8, functionAndID: UInt8) {
        guard let target = lock.withLock({ device }) else { return }
        let status = IOHIDDeviceSetReport(target, kIOHIDReportTypeOutput, CFIndex(Self.reportID), report, report.count)
        switch status {
        case kIOReturnSuccess: return
        case kIOReturnTimeout:
            sendQueue.asyncAfter(deadline: .now() + Self.graceAfterStall) {
                self.fail(.timeout, feature: feature, functionAndID: functionAndID)
            }
        case kIOReturnNotPermitted: fail(.blockedBySystem, feature: feature, functionAndID: functionAndID)
        default: fail(.ioFailure(status), feature: feature, functionAndID: functionAndID)
        }
    }

    /// 只有这笔请求仍在等待时才算失败；已收到回复的不受影响。
    private func fail(_ error: MouseError, feature: UInt8, functionAndID: UInt8) {
        let failed = lock.withLock {
            guard let p = pending, p.feature == feature, p.function == functionAndID else { return false }
            pending = nil
            result = .failure(error)
            return true
        }
        if failed { reply.signal() }
    }
}
