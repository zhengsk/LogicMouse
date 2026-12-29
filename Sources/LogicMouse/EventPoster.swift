import AppKit
import ApplicationServices
import LogicMouseCore

/// 代替鼠标向系统发送按键、点击、滚动和媒体键。需要“辅助功能”权限。
@MainActor
enum EventPoster {
    static var isAllowed: Bool { AXIsProcessTrusted() }

    /// 首次调用会弹出系统授权提示，并把本软件加入“辅助功能”列表。
    static func requestAccess() { AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) }

    /// 按下。返回松开时要执行的操作；一次性的动作返回 nil。
    static func press(_ binding: ButtonBinding) -> (@MainActor () -> Void)? {
        switch binding {
        case .keyboard(let modifiers, let usage): return pressKey(modifiers, usage)
        case .mouse(let mask): return pressMouse(mask)
        case .consumer(let usage): return pressMedia(usage)
        case .function(let function):
            scroll(function)
            return nil
        case .unset, .macro, .unknown: return nil
        }
    }

    /// 打开系统设置里的授权页面。
    static func openAccessSettings() {
        requestAccess()
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    // MARK: 键盘

    static func doubleTap(_ modifiers: KeyModifiers) {
        Task {
            for _ in 0..<2 {
                let release = pressKey(modifiers, 0)
                try? await Task.sleep(for: .milliseconds(30))
                release?()
                try? await Task.sleep(for: .milliseconds(80))
            }
        }
    }

    private static let modifierKeys: [(modifier: KeyModifiers, virtualKey: CGKeyCode, flag: CGEventFlags)] = [
        (.control, 59, .maskControl), (.option, 58, .maskAlternate), (.shift, 56, .maskShift), (.command, 55, .maskCommand),
    ]

    private static func pressKey(_ modifiers: KeyModifiers, _ usage: UInt8) -> (@MainActor () -> Void)? {
        let held = modifierKeys.filter { modifiers.normalized.contains($0.modifier) }
        let key = KeyTable.key(usage: usage)?.virtualKey
        guard key != nil || !held.isEmpty else { return nil }

        // 修饰键也要真的按下，切换应用（⌘⇥）等功能依赖它。
        var flags: CGEventFlags = []
        for modifier in held {
            flags.insert(modifier.flag)
            postKey(modifier.virtualKey, down: true, flags)
        }
        let all = flags
        if let key { postKey(key, down: true, all.union(extraFlags(for: key))) }
        return {
            if let key { postKey(key, down: false, all.union(extraFlags(for: key))) }
            var remaining = all
            for modifier in held.reversed() {
                remaining.remove(modifier.flag)
                postKey(modifier.virtualKey, down: false, remaining)
            }
        }
    }

    /// 真实键盘的方向键和功能键带有这些标志，系统快捷键（如调度中心）会检查。
    private static func extraFlags(for key: UInt16) -> CGEventFlags {
        let arrows: Set<UInt16> = [123, 124, 125, 126]
        if arrows.contains(key) { return [.maskSecondaryFn, .maskNumericPad] }
        let isFunctionKey = KeyTable.key(virtualKey: key).map { (0x3A...0x45).contains($0.usage) || (0x4A...0x4E).contains($0.usage) || $0.usage >= 0x68 } ?? false
        return isFunctionKey ? .maskSecondaryFn : []
    }

    private static func postKey(_ key: CGKeyCode, down: Bool, _ flags: CGEventFlags) {
        let event = CGEvent(keyboardEventSource: CGEventSource(stateID: .hidSystemState), virtualKey: key, keyDown: down)
        event?.flags = flags
        event?.post(tap: .cghidEventTap)
    }

    // MARK: 鼠标

    private static func pressMouse(_ mask: UInt16) -> (@MainActor () -> Void)? {
        guard mask != 0 else { return nil }
        let number = mask.trailingZeroBitCount
        let (button, down, up): (CGMouseButton, CGEventType, CGEventType) = switch number {
        case 0: (.left, .leftMouseDown, .leftMouseUp)
        case 1: (.right, .rightMouseDown, .rightMouseUp)
        default: (.center, .otherMouseDown, .otherMouseUp)
        }
        func post(_ type: CGEventType) {
            guard let location = CGEvent(source: nil)?.location else { return }
            let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: location, mouseButton: button)
            event?.setIntegerValueField(.mouseEventButtonNumber, value: Int64(number))
            event?.setIntegerValueField(.mouseEventClickState, value: 1)
            event?.post(tap: .cghidEventTap)
        }
        post(down)
        return { post(up) }
    }

    private static func scroll(_ function: DeviceFunction) {
        let (vertical, horizontal): (Int32, Int32) = switch function {
        case .scrollUp: (3, 0)
        case .scrollDown: (-3, 0)
        case .tiltLeft: (0, 3)
        case .tiltRight: (0, -3)
        default: (0, 0)
        }
        CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 2, wheel1: vertical, wheel2: horizontal, wheel3: 0)?
            .post(tap: .cghidEventTap)
    }

    // MARK: 媒体键

    /// HID 媒体键编号对应的系统键（IOKit 的 NX_KEYTYPE_*）。
    private static let mediaKeys: [UInt16: Int] = [
        0x00E9: 0, 0x00EA: 1, 0x006F: 2, 0x0070: 3, 0x00E2: 7, 0x00CD: 16, 0x00B5: 17, 0x00B6: 18,
    ]

    private static func pressMedia(_ usage: UInt16) -> (@MainActor () -> Void)? {
        guard let key = mediaKeys[usage] else { return nil }
        func post(down: Bool) {
            let state = down ? 0xA : 0xB
            NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: .init(rawValue: UInt(state << 8)), timestamp: 0,
                               windowNumber: 0, context: nil, subtype: 8, data1: key << 16 | state << 8, data2: -1)?
                .cgEvent?.post(tap: .cghidEventTap)
        }
        post(down: true)
        return { post(down: false) }
    }
}
