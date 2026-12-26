import AppKit
import Carbon.HIToolbox

/// ctrl-opt-cmd-M from anywhere. Registered hot keys need no accessibility permission
/// and the app never sees any other keystroke.
@MainActor
final class Hotkey {
    private var key: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let action: () -> Void

    init(action: @escaping () -> Void) { self.action = action }

    var isEnabled = false {
        didSet { if isEnabled != oldValue { isEnabled ? register() : unregister() } }
    }

    private func register() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            guard let context else { return noErr }
            let address = UInt(bitPattern: context)
            MainActor.assumeIsolated {
                guard let pointer = UnsafeRawPointer(bitPattern: address) else { return }
                Unmanaged<Hotkey>.fromOpaque(pointer).takeUnretainedValue().action()
            }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
        let id = EventHotKeyID(signature: 0x4652_4943 /* FRIC */, id: 1)
        RegisterEventHotKey(UInt32(kVK_ANSI_M), UInt32(controlKey | optionKey | cmdKey), id, GetApplicationEventTarget(), 0, &key)
    }

    private func unregister() {
        if let key { UnregisterEventHotKey(key) }
        if let handler { RemoveEventHandler(handler) }
        key = nil; handler = nil
    }
}
