import AppKit
import LogicMouseCore
import Observation
import SwiftUI

/// 录制期间截获按键。
/// 有“辅助功能”权限时在系统之前截获，不会触发系统和其他软件的快捷键；没有时只能截获本窗口收到的按键。
@MainActor
@Observable
final class KeyRecorder {
    struct Stroke {
        let modifiers: KeyModifiers
        /// 0 表示只按了一下修饰键。
        let usage: UInt8
        let time: TimeInterval
    }

    private enum Kind { case keyDown, keyUp, flagsChanged }

    private(set) var isRecording = false
    @ObservationIgnored private var onStroke: (Stroke) -> Void = { _ in }
    @ObservationIgnored private var taps = ModifierTapDetector()
    /// 已经截获、还没有松开的键。它们的重复和松开也要截获。
    @ObservationIgnored private var pressed: Set<UInt16> = []
    @ObservationIgnored private var tap: CFMachPort?
    @ObservationIgnored private var tapSource: CFRunLoopSource?
    @ObservationIgnored private var monitor: Any?
    @ObservationIgnored private var resignObserver: Any?

    func start(_ onStroke: @escaping (Stroke) -> Void) {
        tearDown()
        self.onStroke = onStroke
        taps = ModifierTapDetector()
        isRecording = true
        if !startTap() { startMonitor() }
        // 切到其他应用时必须停止，否则会截走在那里输入的内容。
        resignObserver = NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.tearDown() }
        }
    }

    /// 停止录制。等按住的键松开后才停止截获，否则按键的自动重复会触发系统快捷键。
    func stop() {
        guard isRecording else { return }
        isRecording = false
        finishIfReleased()
        // 以防收不到松开事件。
        Task {
            try? await Task.sleep(for: .seconds(3))
            if !isRecording { tearDown() }
        }
    }

    private func tearDown() {
        isRecording = false
        pressed = []
        onStroke = { _ in }
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        resignObserver = nil
        if let tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .commonModes) }
        tapSource = nil
        if let tap {
            CFMachPortInvalidate(tap)
            self.tap = nil
            Unmanaged.passUnretained(self).release()   // 对应 startTap 里的 passRetained
        }
    }

    // MARK: 截获

    private func startTap() -> Bool {
        guard EventPoster.isAllowed else { return false }
        let types: [CGEventType] = [.keyDown, .keyUp, .flagsChanged]
        let mask = types.reduce(CGEventMask(0)) { $0 | 1 << $1.rawValue }
        // 截获期间保持自己存在，回调里才能安全使用。
        let context = Unmanaged.passRetained(self)
        let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask, callback: { _, type, event, context in
            // 事件源加在主线程的运行循环上，回调总在主线程。
            let shouldSwallow = MainActor.assumeIsolated {
                Unmanaged<KeyRecorder>.fromOpaque(context!).takeUnretainedValue().receive(type, event)
            }
            return shouldSwallow ? nil : Unmanaged.passUnretained(event)
        }, userInfo: context.toOpaque())
        guard let port else {
            context.release()
            return false
        }
        tap = port
        tapSource = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), tapSource, .commonModes)
        return true
    }

    private func receive(_ type: CGEventType, _ event: CGEvent) -> Bool {
        let kind: Kind
        switch type {
        case .keyDown: kind = .keyDown
        case .keyUp: kind = .keyUp
        case .flagsChanged: kind = .flagsChanged
        default:
            // 系统认为处理太慢时会停用截获，重新启用即可。
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        return handle(kind, key: UInt16(event.getIntegerValueField(.keyboardEventKeycode)),
                      flags: NSEvent.ModifierFlags(rawValue: UInt(event.flags.rawValue)),
                      isRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0)
    }

    private func startMonitor() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [weak self] event in
            guard let self else { return event }
            let kind: Kind = event.type == .keyDown ? .keyDown : event.type == .keyUp ? .keyUp : .flagsChanged
            let isRepeat = kind == .keyDown && event.isARepeat
            return handle(kind, key: event.keyCode, flags: event.modifierFlags, isRepeat: isRepeat) ? nil : event
        }
    }

    // MARK: 处理

    /// 返回 true 表示截下这个事件，不再传给系统。
    private func handle(_ kind: Kind, key: UInt16, flags: NSEvent.ModifierFlags, isRepeat: Bool) -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        switch kind {
        case .keyDown:
            if isRepeat || !isRecording { return pressed.contains(key) }
            pressed.insert(key)
            taps.keyPressed()
            if let info = KeyTable.key(virtualKey: key) {
                onStroke(Stroke(modifiers: Self.modifiers(flags), usage: info.usage, time: now))
            } else {
                NSSound.beep()
            }
            return true
        case .keyUp:
            guard pressed.remove(key) != nil else { return false }
            finishIfReleased()
            return true
        case .flagsChanged:
            // 大写锁定和 fn 不在录制范围内。
            guard let flag = Self.modifierKeys[key] else { return false }
            if pressed.remove(key) == nil {
                // 录制前就按着的键松开时要放行，否则系统会以为它一直按着。
                guard isRecording, flags.contains(flag) else { return false }
                pressed.insert(key)
            }
            if isRecording, let modifiers = taps.change(to: Self.modifiers(flags), at: now) {
                onStroke(Stroke(modifiers: modifiers, usage: 0, time: now))
            }
            finishIfReleased()
            return true
        }
    }

    /// 可能正处在截获的回调里，要等它返回后再停用，否则这个事件会漏给系统。
    private func finishIfReleased() {
        guard !isRecording, pressed.isEmpty else { return }
        Task { if !isRecording, pressed.isEmpty { tearDown() } }
    }

    private static let modifierKeys: [UInt16: NSEvent.ModifierFlags] = [
        59: .control, 62: .control, 58: .option, 61: .option, 56: .shift, 60: .shift, 55: .command, 54: .command,
    ]

    private static func modifiers(_ flags: NSEvent.ModifierFlags) -> KeyModifiers {
        var result: KeyModifiers = []
        if flags.contains(.control) { result.insert(.control) }
        if flags.contains(.option) { result.insert(.option) }
        if flags.contains(.shift) { result.insert(.shift) }
        if flags.contains(.command) { result.insert(.command) }
        return result
    }
}

/// 点一下后按下组合键，或连按两下修饰键，即可录制。单独按 Esc 取消。
struct ShortcutRecorder: View {
    let onRecord: (ButtonBinding) -> Void
    let onDoubleTap: (KeyModifiers) -> Void
    @State private var recorder = KeyRecorder()

    var body: some View {
        Button { recorder.isRecording ? recorder.stop() : start() } label: {
            Label(recorder.isRecording ? "请按下快捷键（Esc 取消）" : "录制快捷键…", systemImage: "keyboard")
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onDisappear { recorder.stop() }
        Text("也可以连按两下 ⌥、⌘ 等修饰键。")
            .font(.caption)
            .foregroundStyle(.secondary)
        RecordingAccessHint()
    }

    private func start() {
        var doubleTap = DoubleTapDetector()
        recorder.start { stroke in
            if stroke.usage == 0 {
                guard doubleTap.tap(stroke.modifiers, at: stroke.time) else { return }
                recorder.stop()
                return onDoubleTap(stroke.modifiers)
            }
            recorder.stop()
            if stroke.usage == 0x29, stroke.modifiers.isEmpty { return }
            onRecord(.keyboard(stroke.modifiers, stroke.usage))
        }
    }
}

/// 没有“辅助功能”权限时，说明录制会触发系统快捷键。
struct RecordingAccessHint: View {
    @State private var isAllowed = EventPoster.isAllowed

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !isAllowed {
                Text("系统快捷键会照常触发。授权“辅助功能”后，录制时不再触发。")
                    .font(.caption)
                    .foregroundStyle(.orange)
                Button("去授权…", action: EventPoster.openAccessSettings).controlSize(.small)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in isAllowed = EventPoster.isAllowed }
    }
}
