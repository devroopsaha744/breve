import AppKit

/// Types text into the front app by pasting, then puts the old clipboard back.
@MainActor
enum Paster {
    private static var restore: Task<Void, Never>?
    private static var saved: [[NSPasteboard.PasteboardType: Data]]?

    /// Returns false when the text could only be left on the clipboard.
    static func insert(_ text: String) -> Bool {
        let board = NSPasteboard.general
        guard AXIsProcessTrusted() else {
            copy(text)
            return false
        }

        // If the previous paste hasn't been undone yet, keep the clipboard saved back then.
        restore?.cancel()
        let original = saved ?? (board.pasteboardItems ?? []).map { item in
            Dictionary(uniqueKeysWithValues: item.types.compactMap { type in item.data(forType: type).map { (type, $0) } })
        }
        saved = original

        board.clearContents()
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        // Asks clipboard managers not to record this.
        item.setData(Data(), forType: .init("org.nspasteboard.TransientType"))
        item.setData(Data(), forType: .init("org.nspasteboard.ConcealedType"))
        board.writeObjects([item])
        let ours = board.changeCount

        pressPaste()

        restore = Task {
            // Apps read the clipboard some time after ⌘V arrives.
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            saved = nil
            guard board.changeCount == ours else { return }  // The user copied something new.
            board.clearContents()
            board.writeObjects(original.map { contents in
                let item = NSPasteboardItem()
                for (type, data) in contents { item.setData(data, forType: type) }
                return item
            })
        }
        return true
    }

    static func copy(_ text: String) {
        restore?.cancel()
        saved = nil
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private static func pressPaste() {
        let source = CGEventSource(stateID: .privateState)
        let key = KeyNames.pasteKey
        for isDown in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: isDown)
            event?.flags = .maskCommand
            event?.setIntegerValueField(.eventSourceUserData, value: KeyTap.ownEventTag)
            event?.post(tap: .cgSessionEventTap)
        }
    }
}
