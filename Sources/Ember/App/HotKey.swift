import AppKit
import Carbon.HIToolbox

/// Shortcut that opens or closes the menu from any app. Carbon is still the only way to register one
/// without asking for the Accessibility permission. Off until one is chosen.
@MainActor
final class HotKey: ObservableObject {
    static let shared = HotKey()
    nonisolated static let preference = "hotKey"

    /// All use the E key, which is at the same place on AZERTY and QWERTY keyboards.
    enum Choice: String, CaseIterable, Identifiable {
        case off = "", controlOption = "⌃⌥E", controlOptionCommand = "⌃⌥⌘E", optionShiftCommand = "⌥⇧⌘E"
        var id: String { rawValue }
        var title: String { self == .off ? tr("Désactivé", "Off") : rawValue }
        var modifiers: Int {
            switch self {
            case .off: 0
            case .controlOption: controlKey | optionKey
            case .controlOptionCommand: controlKey | optionKey | cmdKey
            case .optionShiftCommand: optionKey | shiftKey | cmdKey
            }
        }
    }

    @Published private(set) var choice = Choice.off
    @Published private(set) var problem: String?
    var action: () -> Void = {}
    private var key: EventHotKeyRef?
    private var handler: EventHandlerRef?

    /// Registers the saved shortcut.
    func start(_ action: @escaping () -> Void) {
        self.action = action
        register(Choice(rawValue: UserDefaults.standard.string(forKey: HotKey.preference) ?? "") ?? .off)
    }

    func choose(_ new: Choice) {
        UserDefaults.standard.set(new.rawValue, forKey: HotKey.preference)
        register(new)
    }

    private func register(_ new: Choice) {
        if let key { UnregisterEventHotKey(key) }
        key = nil
        choice = new
        problem = nil
        guard new != .off else { return }
        var status = installHandler()
        if status == noErr {
            status = RegisterEventHotKey(UInt32(kVK_ANSI_E), UInt32(new.modifiers),
                                         EventHotKeyID(signature: 0x456D_6272 /* Embr */, id: 1),
                                         GetApplicationEventTarget(), 0, &key)
        }
        if status != noErr {
            problem = status == OSStatus(eventHotKeyExistsErr)
                ? tr("Ce raccourci est déjà pris par une autre app. Choisis-en un autre.", "This shortcut is already taken by another app. Pick another one.")
                : tr("macOS a refusé ce raccourci (erreur \(status)). Choisis-en un autre.", "macOS refused this shortcut (error \(status)). Pick another one.")
        }
    }

    private func installHandler() -> OSStatus {
        guard handler == nil else { return noErr }
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        return InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            MainActor.assumeIsolated { HotKey.shared.action() }  // Carbon calls it on the main thread
            return noErr
        }, 1, &pressed, nil, &handler)
    }
}
