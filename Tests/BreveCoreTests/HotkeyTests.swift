import Testing
@testable import BreveCore

private let rightOption: UInt64 = 0x40 | 1 << 19
private let leftOption: UInt64 = 0x20 | 1 << 19
private let rightCommand: UInt64 = 0x10 | 1 << 20
private let space: UInt16 = 49
private let optionSpace = Hotkey.key(code: space, modifiers: .option)

@Suite struct HotkeyMachineTests {
    @Test func holdStartsAndFinishes() {
        var m = HotkeyMachine(hold: .modifiers([.rightOption]), toggle: nil)
        #expect(m.handle(.flags(rightOption), at: 0).actions == [.start])
        #expect(m.handle(.flags(0), at: 1).actions == [.finish])
    }

    @Test func otherSideDoesNothing() {
        var m = HotkeyMachine(hold: .modifiers([.rightOption]), toggle: nil)
        #expect(m.handle(.flags(leftOption), at: 0).actions.isEmpty)
    }

    @Test func quickTapIsDiscarded() {
        var m = HotkeyMachine(hold: .modifiers([.rightOption]), toggle: nil)
        _ = m.handle(.flags(rightOption), at: 0)
        #expect(m.handle(.flags(0), at: 0.1).actions == [.cancel])
    }

    @Test func typingWhileHoldingCancelsAndPassesTheKey() {
        var m = HotkeyMachine(hold: .modifiers([.rightOption]), toggle: nil)
        _ = m.handle(.flags(rightOption), at: 0)
        let out = m.handle(.down(code: 14, flags: rightOption, isRepeat: false), at: 0.5)
        #expect(out == .init(actions: [.cancel], swallow: false))
        #expect(m.handle(.flags(0), at: 1).actions.isEmpty)
    }

    @Test func extraModifierCancels() {
        var m = HotkeyMachine(hold: .modifiers([.rightOption]), toggle: nil)
        _ = m.handle(.flags(rightOption), at: 0)
        #expect(m.handle(.flags(rightOption | rightCommand), at: 1).actions == [.cancel])
        #expect(m.handle(.flags(rightOption), at: 2).actions.isEmpty)
    }

    @Test func comboHoldSwallowsRepeatsAndRelease() {
        var m = HotkeyMachine(hold: optionSpace, toggle: nil)
        #expect(m.handle(.down(code: space, flags: leftOption, isRepeat: false), at: 0) == .init(actions: [.start], swallow: true))
        #expect(m.handle(.down(code: space, flags: leftOption, isRepeat: true), at: 0.4) == .init(actions: [], swallow: true))
        #expect(m.handle(.up(code: space), at: 1) == .init(actions: [.finish], swallow: true))
        #expect(m.handle(.up(code: space), at: 2).swallow == false)
    }

    @Test func toggleStartsThenFinishes() {
        var m = HotkeyMachine(hold: nil, toggle: optionSpace)
        for expected in [HotkeyMachine.Action.start, .finish] {
            #expect(m.handle(.down(code: space, flags: leftOption, isRepeat: false), at: 0).actions == [expected])
            #expect(m.handle(.up(code: space), at: 0.1).actions.isEmpty)
        }
    }

    @Test func modifierToggleFiresOnReleaseOnly() {
        var m = HotkeyMachine(hold: nil, toggle: .modifiers([.rightCommand]))
        #expect(m.handle(.flags(rightCommand), at: 0).actions.isEmpty)
        #expect(m.handle(.flags(0), at: 0.1).actions == [.start])
        _ = m.handle(.flags(rightCommand), at: 1)
        _ = m.handle(.down(code: 8, flags: rightCommand, isRepeat: false), at: 1.1)
        #expect(m.handle(.flags(0), at: 1.2).actions.isEmpty)
    }

    @Test func toggleBuiltOnHoldModifier() {
        var m = HotkeyMachine(hold: .modifiers([.rightOption]), toggle: optionSpace)
        _ = m.handle(.flags(rightOption), at: 0)
        #expect(m.handle(.down(code: space, flags: rightOption, isRepeat: false), at: 0.2).actions == [.cancel, .start])
        #expect(m.handle(.flags(0), at: 0.5).actions.isEmpty)
        #expect(m.handle(.flags(rightOption), at: 3).actions == [.finish])
    }

    @Test func escapeCancelsOnlyWhileDictating() {
        var m = HotkeyMachine(hold: nil, toggle: optionSpace)
        #expect(m.handle(.down(code: 53, flags: 0, isRepeat: false), at: 0).swallow == false)
        _ = m.handle(.down(code: space, flags: leftOption, isRepeat: false), at: 1)
        #expect(m.handle(.down(code: 53, flags: 0, isRepeat: false), at: 2) == .init(actions: [.cancel], swallow: true))
    }
}

@Suite struct HotkeyCaptureTests {
    @Test func capturesModifierChordOnRelease() {
        var c = HotkeyCapture()
        #expect(c.handle(.flags(rightOption)) == .waiting)
        #expect(c.handle(.flags(rightOption | rightCommand)) == .waiting)
        #expect(c.handle(.flags(rightOption)) == .waiting)
        #expect(c.handle(.flags(0)) == .captured(.modifiers([.rightOption, .rightCommand])))
    }

    @Test func capturesComboRejectsPlainLetters() {
        var c = HotkeyCapture()
        #expect(c.handle(.down(code: 2, flags: 0, isRepeat: false)) == .invalid)
        #expect(c.handle(.down(code: 2, flags: 1 << 17, isRepeat: false)) == .invalid)
        #expect(c.handle(.down(code: 96, flags: 0, isRepeat: false)) == .captured(.key(code: 96, modifiers: [])))
        #expect(c.handle(.down(code: space, flags: leftOption, isRepeat: false)) == .captured(optionSpace))
        #expect(c.handle(.down(code: 53, flags: 0, isRepeat: false)) == .cancelled)
        #expect(c.handle(.down(code: 51, flags: 0, isRepeat: false)) == .cleared)
    }
}
