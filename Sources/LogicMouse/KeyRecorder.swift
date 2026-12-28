import AppKit
import LogicMouseCore
import Observation
import SwiftUI

/// 录制期间截获本窗口收到的按键。只在本软件处于前台时有效，不需要额外权限。
@MainActor
@Observable
final class KeyRecorder {
    struct Stroke {
        let modifiers: KeyModifiers
        let usage: UInt8
        let time: TimeInterval
    }

    private(set) var isRecording = false
    @ObservationIgnored private var monitor: Any?

    func start(_ onStroke: @escaping (Stroke) -> Void) {
        stop()
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.isARepeat { return nil }
            if let key = KeyTable.key(virtualKey: event.keyCode) {
                onStroke(Stroke(modifiers: Self.modifiers(event.modifierFlags), usage: key.usage, time: event.timestamp))
            } else {
                NSSound.beep()
            }
            return nil
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        isRecording = false
    }

    private static func modifiers(_ flags: NSEvent.ModifierFlags) -> KeyModifiers {
        var result: KeyModifiers = []
        if flags.contains(.control) { result.insert(.control) }
        if flags.contains(.option) { result.insert(.option) }
        if flags.contains(.shift) { result.insert(.shift) }
        if flags.contains(.command) { result.insert(.command) }
        return result
    }
}

/// 点一下后按下组合键即可录制。单独按 Esc 取消。
struct ShortcutRecorder: View {
    let onRecord: (ButtonBinding) -> Void
    @State private var recorder = KeyRecorder()

    var body: some View {
        Button { recorder.isRecording ? recorder.stop() : start() } label: {
            Label(recorder.isRecording ? "请按下快捷键（Esc 取消）" : "录制快捷键…", systemImage: "keyboard")
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onDisappear { recorder.stop() }
    }

    private func start() {
        recorder.start { stroke in
            recorder.stop()
            if stroke.usage == 0x29, stroke.modifiers.isEmpty { return }
            onRecord(.keyboard(stroke.modifiers, stroke.usage))
        }
    }
}
