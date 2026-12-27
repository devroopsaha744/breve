import AppKit
import BreveCore
import FluidAudio
import SwiftUI

@main
enum Main {
    // Not async: app.run() inside an async main would keep main-actor tasks from ever running.
    @MainActor static func main() {
        let arguments = CommandLine.arguments
        if let index = arguments.firstIndex(of: "--transcribe") {
            Task { exit(await transcribe(Array(arguments[(index + 1)...]))) }
            dispatchMain()
        }
        let app = NSApplication.shared
        #if DEBUG
        if let index = arguments.firstIndex(of: "--snapshots"), index + 1 < arguments.count {
            app.setActivationPolicy(.accessory)
            Task {
                do { try await Snapshots.run(into: URL(filePath: arguments[index + 1])) } catch { print(error) }
                exit(0)
            }
            return app.run()
        }
        #endif
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }

    /// `Breve --transcribe audio.wav [clean|light|world]` prints the text and quits.
    private static func transcribe(_ arguments: [String]) async -> Int32 {
        func log(_ text: String) { FileHandle.standardError.write(Data((text + "\n").utf8)) }
        var settings = Settings()
        guard let path = arguments.first else {
            log("usage: Breve --transcribe <audio file> [clean|light|world]")
            return 64
        }
        if arguments.count > 1 {
            guard let model = SpeechModel(rawValue: arguments[1]) else {
                log("unknown model: \(arguments[1])")
                return 64
            }
            settings.model = model
        }
        do {
            let samples = try AudioConverter().resampleAudioFile(URL(filePath: path))
            let engine = SpeechEngine()
            if !settings.model.isDownloaded { log("Downloading \(settings.model.name), \(settings.model.size)") }
            try await engine.load(settings.model)
            let clock = ContinuousClock()
            let start = clock.now
            let text = AppModel.polish(try await engine.transcribe(samples), with: settings)
            log("transcribed in \(clock.now - start)")
            print(text)
            return 0
        } catch {
            log("error: \(error.localizedDescription)")
            return 1
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let model = AppModel()
    private var overlay: OverlayPanel?
    private var statusItem: NSStatusItem?
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMainMenu()
        overlay = OverlayPanel(model: model)

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = Self.menuBarIcon
        item.button?.setAccessibilityLabel("Breve")
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item

        model.showSettings = { [weak self] in self?.openSettings() }
        model.refreshPermissions()
        model.launch()
        if !model.hasMicrophone || !model.hasAccessibility || model.modelState == .missing { openSettings() }
        model.askForPermissions()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openSettings()
        return false
    }

    static let menuBarIcon: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            let path = NSBezierPath(cgPath: BreveCurve(depth: 1).path(in: CGRect(x: 4.5, y: 7.25, width: 9, height: 3.5)).cgPath)
            path.lineWidth = 1.4
            path.lineCapStyle = .round
            path.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }()

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let isListening = model.phase == .listening
        add(isListening ? "Finish Dictation" : "Start Dictation", #selector(toggleDictation), to: menu)
        if isListening { add("Discard Dictation", #selector(discardDictation), to: menu) }
        if !model.history.isEmpty { add("Copy Last Dictation", #selector(copyLast), to: menu) }
        menu.addItem(.separator())
        add("Settings…", #selector(openSettings), key: ",", to: menu)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Breve", action: #selector(NSApplication.terminate), keyEquivalent: "q")
    }

    private func add(_ title: String, _ action: Selector, key: String = "", to menu: NSMenu) {
        menu.addItem(withTitle: title, action: action, keyEquivalent: key).target = self
    }

    @objc private func toggleDictation() { model.toggleFromMenu() }
    @objc private func discardDictation() { model.cancelFromMenu() }
    @objc private func copyLast() { if let last = model.history.first { Paster.copy(last.text) } }

    @objc private func openSettings() {
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: model)))
            window.title = "Breve"
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.isReleasedWhenClosed = false
            // Come to the desktop the user is on, including over a full-screen app.
            window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            window.center()
            self.window = window
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }

    private func installMainMenu() {
        let app = NSMenu(title: "Breve")
        app.addItem(withTitle: "About Breve", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        add("Settings…", #selector(openSettings), key: ",", to: app)
        app.addItem(.separator())
        app.addItem(withTitle: "Hide Breve", action: #selector(NSApplication.hide), keyEquivalent: "h")
        app.addItem(withTitle: "Quit Breve", action: #selector(NSApplication.terminate), keyEquivalent: "q")

        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll), keyEquivalent: "a")

        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize), keyEquivalent: "m")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose), keyEquivalent: "w")

        let main = NSMenu()
        for menu in [app, edit, window] {
            let item = NSMenuItem()
            item.submenu = menu
            main.addItem(item)
        }
        NSApp.mainMenu = main
        NSApp.windowsMenu = window
    }
}
