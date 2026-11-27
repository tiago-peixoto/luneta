import Carbon.HIToolbox

/// A system-wide shortcut through Carbon's hot key API, which needs no Accessibility permission.
@MainActor
final class HotKey {
    static let display = "⌃⌥A"

    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private let action: () -> Void

    /// Fails when macOS refuses the registration. It does not detect another app using the same shortcut.
    init?(action: @escaping () -> Void) {
        self.action = action
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let installed = InstallEventHandler(GetApplicationEventTarget(), { _, _, userData in
            guard let userData else { return OSStatus(eventNotHandledErr) }
            let hotKey = Unmanaged<HotKey>.fromOpaque(userData).takeUnretainedValue()
            MainActor.assumeIsolated { hotKey.action() }
            return noErr
        }, 1, &eventType, Unmanaged.passUnretained(self).toOpaque(), &handlerRef)
        let registered = RegisterEventHotKey(
            UInt32(kVK_ANSI_A), UInt32(controlKey | optionKey),
            EventHotKeyID(signature: OSType(0x4C4E_5441), id: 1), // "LNTA"
            GetApplicationEventTarget(), 0, &hotKeyRef
        )
        guard installed == noErr, registered == noErr else {
            // The handler holds an unretained pointer to self, which is about to be freed.
            if let handlerRef { RemoveEventHandler(handlerRef) }
            return nil
        }
    }
}
