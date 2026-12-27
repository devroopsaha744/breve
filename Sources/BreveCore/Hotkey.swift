import Foundation

/// Side-agnostic modifiers, used with a regular key (⌥Space).
public struct Modifiers: OptionSet, Codable, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let control = Modifiers(rawValue: 1)
    public static let option = Modifiers(rawValue: 2)
    public static let shift = Modifiers(rawValue: 4)
    public static let command = Modifiers(rawValue: 8)

    /// From the raw value of `CGEventFlags` or `NSEvent.ModifierFlags`.
    public init(flags: UInt64) {
        var result: Modifiers = []
        if flags & (1 << 18) != 0 { result.insert(.control) }
        if flags & (1 << 19) != 0 { result.insert(.option) }
        if flags & (1 << 17) != 0 { result.insert(.shift) }
        if flags & (1 << 20) != 0 { result.insert(.command) }
        self = result
    }
}

/// A physical modifier key. Raw values are macOS virtual key codes.
public enum ModifierKey: UInt16, Codable, CaseIterable, Hashable, Sendable {
    case fn = 63
    case leftControl = 59, rightControl = 62
    case leftOption = 58, rightOption = 61
    case leftShift = 56, rightShift = 60
    case leftCommand = 55, rightCommand = 54

    /// Device-dependent bit that is set while this exact key is down.
    var flag: UInt64 {
        switch self {
        case .fn: 0x800000
        case .leftControl: 0x1
        case .rightControl: 0x2000
        case .leftOption: 0x20
        case .rightOption: 0x40
        case .leftShift: 0x2
        case .rightShift: 0x4
        case .leftCommand: 0x8
        case .rightCommand: 0x10
        }
    }

    public static func pressed(in flags: UInt64) -> Set<ModifierKey> {
        Set(allCases.filter { flags & $0.flag != 0 })
    }

    public var label: String {
        switch self {
        case .fn: "fn"
        case .leftControl: "Left ⌃"
        case .rightControl: "Right ⌃"
        case .leftOption: "Left ⌥"
        case .rightOption: "Right ⌥"
        case .leftShift: "Left ⇧"
        case .rightShift: "Right ⇧"
        case .leftCommand: "Left ⌘"
        case .rightCommand: "Right ⌘"
        }
    }
}

public enum Hotkey: Codable, Hashable, Sendable {
    /// Only modifier keys, for example Right ⌥ or fn.
    case modifiers(Set<ModifierKey>)
    /// A regular key, usually with modifiers.
    case key(code: UInt16, modifiers: Modifiers)

    static let functionKeys: Set<UInt16> = [
        122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90,
    ]

    /// Plain letters, or shift plus a letter, would make normal typing impossible.
    public static func isUsable(code: UInt16, modifiers: Modifiers) -> Bool {
        functionKeys.contains(code) || !modifiers.isDisjoint(with: [.control, .option, .command])
    }

    /// One string per keycap. `keyName` resolves a key code for the current keyboard layout.
    public func labels(keyName: (UInt16) -> String) -> [String] {
        switch self {
        case .modifiers(let keys):
            return ModifierKey.allCases.filter(keys.contains).map(\.label)
        case .key(let code, let modifiers):
            var parts: [String] = []
            if modifiers.contains(.control) { parts.append("⌃") }
            if modifiers.contains(.option) { parts.append("⌥") }
            if modifiers.contains(.shift) { parts.append("⇧") }
            if modifiers.contains(.command) { parts.append("⌘") }
            return parts + [keyName(code)]
        }
    }
}

public enum KeyInput: Equatable, Sendable {
    case flags(UInt64)
    case down(code: UInt16, flags: UInt64, isRepeat: Bool)
    case up(code: UInt16)
}

let escapeKey: UInt16 = 53
let deleteKey: UInt16 = 51

/// Turns raw key presses into a new shortcut while the user is recording one.
public struct HotkeyCapture {
    public enum Result: Equatable { case waiting, invalid, cancelled, cleared, captured(Hotkey) }
    private var peak: Set<ModifierKey> = []

    public init() {}

    public mutating func handle(_ input: KeyInput) -> Result {
        switch input {
        case .flags(let flags):
            let now = ModifierKey.pressed(in: flags)
            if now.isEmpty, !peak.isEmpty {
                defer { peak = [] }
                return .captured(.modifiers(peak))
            }
            peak.formUnion(now)
            return .waiting
        case .down(let code, let flags, _):
            let modifiers = Modifiers(flags: flags)
            peak = []
            if modifiers.isEmpty, code == escapeKey { return .cancelled }
            if modifiers.isEmpty, code == deleteKey { return .cleared }
            guard Hotkey.isUsable(code: code, modifiers: modifiers) else { return .invalid }
            return .captured(.key(code: code, modifiers: modifiers))
        case .up:
            return .waiting
        }
    }
}
