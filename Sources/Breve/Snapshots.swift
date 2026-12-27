#if DEBUG
import AppKit
import BreveCore
import SwiftUI

/// `swift run Breve --snapshots <folder>` renders each screen to a PNG, without any system permissions.
@MainActor
enum Snapshots {
    static func run(into folder: URL) async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let model = AppModel()
        for scheme in [NSAppearance.Name.aqua, .darkAqua] {
            for tab in SettingsView.Tab.allCases {
                let window = show(SettingsView(model: model, tab: tab), size: NSSize(width: 540, height: 560), appearance: scheme)
                try await Task.sleep(for: .milliseconds(500))
                try save(window, to: folder.appending(path: "\(tab.rawValue)-\(scheme == .aqua ? "light" : "dark").png"))
                window.close()
            }
        }

        let phases: [(String, Phase, Float)] = [
            ("quiet", .listening, 0), ("loud", .listening, 0.9), ("transcribing", .transcribing, 0),
            ("notice", .notice("Didn’t catch that"), 0),
        ]
        for (name, phase, level) in phases {
            let window = show(OverlayView(phase: phase, level: level), size: NSSize(width: 420, height: 60), appearance: .aqua)
            try await Task.sleep(for: .milliseconds(300))
            try save(window, to: folder.appending(path: "overlay-\(name).png"))
            window.close()
        }
        let icon = Image(nsImage: AppDelegate.menuBarIcon).foregroundStyle(.black).frame(width: 60, height: 24)
        let window = show(icon, size: NSSize(width: 60, height: 24), appearance: .aqua)
        try await Task.sleep(for: .milliseconds(300))
        try save(window, to: folder.appending(path: "menubar.png"))
        window.close()
    }

    private static func show(_ view: some View, size: NSSize, appearance: NSAppearance.Name) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.title = "Breve"
        window.appearance = NSAppearance(named: appearance)
        window.contentView = NSHostingView(rootView: view)
        window.setFrameOrigin(NSPoint(x: 40, y: 40))
        window.orderFrontRegardless()
        return window
    }

    private static func save(_ window: NSWindow, to file: URL) throws {
        guard let view = window.contentView?.superview, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])?.write(to: file)
    }
}
#endif
