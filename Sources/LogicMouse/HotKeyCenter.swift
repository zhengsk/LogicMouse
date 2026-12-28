import Carbon.HIToolbox
import LogicMouseCore

/// 用系统全局热键接收鼠标发出的触发组合键，不需要“辅助功能”权限。
@MainActor
final class HotKeyCenter {
    private static let signature: OSType = 0x4C4D_4143 // 'LMAC'
    private var registered: [(ref: EventHotKeyRef, trigger: Trigger)] = []
    private var handler: EventHandlerRef?
    var onTrigger: ((Trigger) -> Void)?

    func register(_ triggers: [Trigger]) {
        installHandlerIfNeeded()
        registered.forEach { UnregisterEventHotKey($0.ref) }
        registered = []
        for trigger in triggers {
            guard let key = KeyTable.key(usage: trigger.usage) else { continue }
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: Self.signature, id: UInt32(registered.count))
            let status = RegisterEventHotKey(UInt32(key.virtualKey), Self.carbonFlags(trigger.modifiers), id,
                                             GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref { registered.append((ref, trigger)) }
        }
    }

    private func installHandlerIfNeeded() {
        guard handler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let center = Unmanaged<HotKeyCenter>.fromOpaque(context!).takeUnretainedValue()
            let index = Int(id.id)
            // Carbon 事件总在主线程派发。
            MainActor.assumeIsolated {
                if center.registered.indices.contains(index) { center.onTrigger?(center.registered[index].trigger) }
            }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    private static func carbonFlags(_ m: KeyModifiers) -> UInt32 {
        var flags = 0
        if m.contains(.control) { flags |= controlKey }
        if m.contains(.option) { flags |= optionKey }
        if m.contains(.shift) { flags |= shiftKey }
        if m.contains(.command) { flags |= cmdKey }
        return UInt32(flags)
    }
}
