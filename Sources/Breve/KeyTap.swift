import ApplicationServices
import BreveCore
import Carbon.HIToolbox

/// Watches the keyboard system-wide. Needs the Accessibility permission.
@MainActor
final class KeyTap {
    /// Marks key presses Breve sends itself, so it never reacts to its own ⌘V.
    static let ownEventTag: Int64 = 0x4252_4556

    var machine: HotkeyMachine
    /// While a shortcut is being recorded in settings, every key passes through.
    var isPaused = false
    var onAction: (HotkeyMachine.Action) -> Void = { _ in }

    private var tap: CFMachPort?

    init(machine: HotkeyMachine) { self.machine = machine }

    var isRunning: Bool { tap != nil }

    func start() {
        guard tap == nil, AXIsProcessTrusted() else { return }
        let types: [CGEventType] = [.flagsChanged, .keyDown, .keyUp]
        let mask = types.reduce(CGEventMask(0)) { $0 | 1 << CGEventMask($1.rawValue) }
        tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, context in
                let tap = Unmanaged<KeyTap>.fromOpaque(context!).takeUnretainedValue()
                // The run loop source is on the main thread.
                let swallow = MainActor.assumeIsolated { tap.handle(type, event) }
                return swallow ? nil : Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque())
        guard let tap else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    func stop() {
        guard let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        CFMachPortInvalidate(tap)
        self.tap = nil
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        guard !isPaused, event.getIntegerValueField(.eventSourceUserData) != Self.ownEventTag else { return false }

        let code = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        let input: KeyInput
        switch type {
        case .flagsChanged: input = .flags(event.flags.rawValue)
        case .keyDown:
            input = .down(
                code: code, flags: event.flags.rawValue,
                isRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0)
        case .keyUp: input = .up(code: code)
        default: return false
        }
        let output = machine.handle(input, at: ProcessInfo.processInfo.systemUptime)
        // Return from the tap first: a slow callback delays typing everywhere.
        for action in output.actions {
            DispatchQueue.main.async { self.onAction(action) }
        }
        return output.swallow
    }
}

enum KeyNames {
    private static let special: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "Return", kVK_Tab: "Tab", kVK_Delete: "Delete",
        kVK_ForwardDelete: "⌦", kVK_Escape: "Esc", kVK_LeftArrow: "←", kVK_RightArrow: "→",
        kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_Home: "Home", kVK_End: "End",
        kVK_PageUp: "Page Up", kVK_PageDown: "Page Down", kVK_ANSI_KeypadEnter: "Enter",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17",
        kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20",
    ]

    static func name(for code: UInt16) -> String {
        special[Int(code)] ?? character(for: code)?.uppercased() ?? "Key \(code)"
    }

    /// The key that types "v" on the current layout, so ⌘V also works on Dvorak.
    static var pasteKey: CGKeyCode {
        let fallback = CGKeyCode(kVK_ANSI_V)
        if character(for: fallback) == "v" { return fallback }
        return (0..<128).first { character(for: $0) == "v" } ?? fallback
    }

    private static func character(for code: UInt16) -> String? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
            let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
        var deadKeys: UInt32 = 0
        var length = 0
        var characters = [UniChar](repeating: 0, count: 4)
        let status = data.withUnsafeBytes { bytes in
            UCKeyTranslate(
                bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress!, code, UInt16(kUCKeyActionDisplay), 0,
                UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeys, 4, &length, &characters)
        }
        guard status == noErr, length > 0 else { return nil }
        let text = String(utf16CodeUnits: characters, count: length)
        return text.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters)).isEmpty ? nil : text
    }
}
