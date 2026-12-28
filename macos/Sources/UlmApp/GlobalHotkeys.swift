import AppKit
import Carbon.HIToolbox

/// System-wide hotkeys via Carbon `RegisterEventHotKey`. No Accessibility permission.
final class GlobalHotkeys {
    enum Action: UInt32 {
        case playPause = 1
        case next = 2
        case previous = 3
        case toggleVisible = 4
        case jump = 5
    }

    var onAction: ((Action) -> Void)?
    private var refs: [Action: EventHotKeyRef] = [:]
    private var handler: EventHandlerRef?
    private(set) var enabled = false

    func setEnabled(_ enabled: Bool) {
        self.enabled = enabled
        if enabled {
            register()
        } else {
            unregister()
        }
    }

    private func register() {
        unregister()
        installHandler()
        // Control-Option chords: available system-wide without stealing media keys.
        register(.playPause, key: UInt32(kVK_Space), modifiers: UInt32(controlKey | optionKey))
        register(.next, key: UInt32(kVK_RightArrow), modifiers: UInt32(controlKey | optionKey))
        register(.previous, key: UInt32(kVK_LeftArrow), modifiers: UInt32(controlKey | optionKey))
        register(.toggleVisible, key: UInt32(kVK_ANSI_U), modifiers: UInt32(controlKey | optionKey))
        register(.jump, key: UInt32(kVK_ANSI_J), modifiers: UInt32(controlKey | optionKey))
    }

    private func register(_ action: Action, key: UInt32, modifiers: UInt32) {
        var ref: EventHotKeyRef?
        let identifier = EventHotKeyID(signature: OSType(0x554C4D48), id: action.rawValue) // 'ULMH'
        let status = RegisterEventHotKey(key, modifiers, identifier, GetApplicationEventTarget(), 0, &ref)
        if status == noErr, let ref {
            refs[action] = ref
        }
    }

    private func unregister() {
        for (_, ref) in refs {
            UnregisterEventHotKey(ref)
        }
        refs.removeAll()
    }

    private func installHandler() {
        guard handler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let callback: EventHandlerUPP = { _, event, userData in
            guard let userData, let event else { return noErr }
            let hotkeys = Unmanaged<GlobalHotkeys>.fromOpaque(userData).takeUnretainedValue()
            var identifier = EventHotKeyID()
            GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &identifier
            )
            if let action = Action(rawValue: identifier.id) {
                DispatchQueue.main.async {
                    hotkeys.onAction?(action)
                }
            }
            return noErr
        }
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), callback, 1, &spec, selfPtr, &handler)
    }
}
