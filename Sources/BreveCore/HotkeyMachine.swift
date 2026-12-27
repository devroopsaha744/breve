import Foundation

/// Decides when dictation starts and stops from a stream of global key events.
///
/// Two shortcuts are live at once: `hold` records while it is pressed, `toggle`
/// starts hands-free dictation and ends it when pressed again. Escape cancels.
public struct HotkeyMachine {
    public enum Action: Equatable, Sendable { case start, finish, cancel }
    public struct Output: Equatable {
        public var actions: [Action] = []
        /// True when the event belongs to Breve and must not reach the front app.
        public var swallow = false
    }

    enum State: Equatable { case idle, holding(since: TimeInterval), handsFree }

    public var hold: Hotkey?
    public var toggle: Hotkey?
    /// A shorter hold is treated as an accidental tap.
    public var minimumHold: TimeInterval = 0.25

    private(set) var state = State.idle
    private var pressed: Set<ModifierKey> = []
    /// A modifier-only toggle fires on release, so ⌥-click and ⌥e still work.
    private var toggleArmed = false
    private var swallowedKeys: Set<UInt16> = []

    public init(hold: Hotkey?, toggle: Hotkey?) {
        self.hold = hold
        self.toggle = toggle
    }

    /// Call when dictation starts or ends for a reason other than a key press.
    public mutating func sync(handsFree: Bool) {
        state = handsFree ? .handsFree : .idle
        toggleArmed = false
    }

    public mutating func handle(_ input: KeyInput, at time: TimeInterval) -> Output {
        switch input {
        case .flags(let flags): return handleFlags(flags, at: time)
        case .down(let code, let flags, let isRepeat):
            return handleDown(code, Modifiers(flags: flags), isRepeat: isRepeat, at: time)
        case .up(let code): return handleUp(code, at: time)
        }
    }

    private mutating func handleFlags(_ flags: UInt64, at time: TimeInterval) -> Output {
        let before = pressed
        pressed = ModifierKey.pressed(in: flags)
        guard pressed != before else { return Output() }
        let grew = pressed.isStrictSuperset(of: before)
        var output = Output()

        if case .holding(let since) = state, case .modifiers(let keys) = hold, pressed != keys {
            // Extra modifier: the user is reaching for some other shortcut.
            output.actions.append(grew ? .cancel : finishOrCancel(since: since, at: time))
            state = .idle
        }

        if toggleArmed, !grew {
            toggleArmed = false
            output.actions.append(flipHandsFree())
            return output
        }
        toggleArmed = false

        guard grew else { return output }
        if case .modifiers(let keys) = toggle, pressed == keys {
            toggleArmed = true
        } else if case .modifiers(let keys) = hold, pressed == keys {
            output.actions.append(beginHold(at: time))
        }
        return output
    }

    private mutating func handleDown(
        _ code: UInt16, _ modifiers: Modifiers, isRepeat: Bool, at time: TimeInterval
    ) -> Output {
        toggleArmed = false
        if swallowedKeys.contains(code) {
            if isRepeat { return Output(swallow: true) }
            swallowedKeys.remove(code)  // Its key-up was missed.
        }
        var output = Output()

        if code == escapeKey, state != .idle {
            state = .idle
            swallowedKeys.insert(code)
            return Output(actions: [.cancel], swallow: true)
        }
        if case .holding = state, case .modifiers = hold {
            output.actions.append(.cancel)
            state = .idle
        }
        guard !isRepeat else { return output }

        let combo = Hotkey.key(code: code, modifiers: modifiers)
        if combo == toggle {
            output.actions.append(flipHandsFree())
        } else if combo == hold {
            output.actions.append(beginHold(at: time))
        } else {
            return output
        }
        swallowedKeys.insert(code)
        output.swallow = true
        return output
    }

    private mutating func handleUp(_ code: UInt16, at time: TimeInterval) -> Output {
        guard swallowedKeys.remove(code) != nil else { return Output() }
        var output = Output(swallow: true)
        if case .holding(let since) = state, case .key(let holdCode, _) = hold, holdCode == code {
            output.actions.append(finishOrCancel(since: since, at: time))
            state = .idle
        }
        return output
    }

    private mutating func beginHold(at time: TimeInterval) -> Action {
        if state == .handsFree {
            state = .idle
            return .finish
        }
        state = .holding(since: time)
        return .start
    }

    private mutating func flipHandsFree() -> Action {
        if state == .idle {
            state = .handsFree
            return .start
        }
        state = .idle
        return .finish
    }

    private func finishOrCancel(since: TimeInterval, at time: TimeInterval) -> Action {
        time - since < minimumHold ? .cancel : .finish
    }
}
