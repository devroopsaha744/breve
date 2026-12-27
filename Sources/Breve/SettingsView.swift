import BreveCore
import SwiftUI

struct SettingsView: View {
    @Bindable var model: AppModel
    @State var tab = Tab.keys

    enum Tab: String, CaseIterable, Identifiable {
        case keys = "Keys", models = "Model", text = "Text", history = "History"
        var id: String { rawValue }
        var symbol: String {
            switch self {
            case .keys: "keyboard"
            case .models: "waveform"
            case .text: "textformat"
            case .history: "clock"
            }
        }
    }

    var body: some View {
        TabView(selection: $tab) {
            ForEach(Tab.allCases) { tab in
                page(tab)
                    .formStyle(.grouped)
                    .tabItem { Label(tab.rawValue, systemImage: tab.symbol) }
                    .tag(tab)
            }
        }
        .padding(.top, 8)
        .frame(width: 540, height: 560)
    }

    @ViewBuilder private func page(_ tab: Tab) -> some View {
        switch tab {
        case .keys: KeysPage(model: model, showModels: { self.tab = .models })
        case .models: ModelsPage(model: model)
        case .text: TextPage(model: model)
        case .history: HistoryPage(model: model)
        }
    }
}

// MARK: Keys

private struct KeysPage: View {
    @Bindable var model: AppModel
    let showModels: () -> Void
    @State private var opensAtLogin = false

    var body: some View {
        Form {
            if !model.isReady {
                Section("Finish setting up") {
                    SetupRow(
                        title: "Microphone", detail: "To hear you. Audio never leaves this Mac.",
                        done: model.hasMicrophone, action: "Allow", perform: model.requestMicrophone)
                    SetupRow(
                        title: "Accessibility", detail: "To notice your shortcut and paste text for you.",
                        done: model.hasAccessibility, action: "Allow", perform: model.requestAccessibility)
                    SetupRow(
                        title: "Speech model", detail: "\(model.settings.model.name), \(model.settings.model.size)",
                        done: model.modelState == .ready, action: "Choose", perform: showModels)
                }
            }

            Section {
                ShortcutRow(
                    title: "Push to talk", detail: "Hold while you speak, let go to paste.",
                    hotkey: $model.settings.hold, other: $model.settings.toggle, keys: model.keys)
                ShortcutRow(
                    title: "Hands-free", detail: "Press once to start, again to paste.",
                    hotkey: $model.settings.toggle, other: $model.settings.hold, keys: model.keys)
            } header: {
                Text("Shortcuts")
            } footer: {
                Text("Click a shortcut, then press the keys you want. A single key like Right ⌥ or fn works too. Press Esc while dictating to discard it.")
                    .foregroundStyle(.secondary)
            }

            Section("General") {
                Toggle("Open at login", isOn: $opensAtLogin)
                    .onChange(of: opensAtLogin) { _, value in
                        guard value != model.opensAtLogin else { return }
                        model.opensAtLogin = value
                        opensAtLogin = model.opensAtLogin
                    }
                Toggle("Play a sound when dictation starts and ends", isOn: $model.settings.playSounds)
            }
        }
        .onAppear { opensAtLogin = model.opensAtLogin }
    }
}

private struct SetupRow: View {
    let title: String
    let detail: String
    let done: Bool
    let action: String
    let perform: () -> Void

    var body: some View {
        LabeledContent {
            if done {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel("Done")
            } else {
                Button(action, action: perform).accessibilityLabel("\(action) \(title)")
            }
        } label: {
            Text(title)
            Text(detail)
        }
    }
}

private struct ShortcutRow: View {
    let title: String
    let detail: String
    @Binding var hotkey: Hotkey?
    @Binding var other: Hotkey?
    let keys: KeyTap

    @State private var capture: HotkeyCapture?
    @State private var monitor: Any?
    @State private var warning: String?

    var body: some View {
        LabeledContent {
            Button { capture == nil ? begin() : end() } label: { keycaps }
                .buttonStyle(.plain)
                .accessibilityLabel("\(title) shortcut")
                .accessibilityValue(hotkey?.labels(keyName: KeyNames.name).joined(separator: " ") ?? "Not set")
        } label: {
            Text(title)
            Text(warning ?? detail)
        }
        .onDisappear(perform: end)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in end() }
    }

    @ViewBuilder private var keycaps: some View {
        if capture != nil {
            Text("Press keys…")
                .foregroundStyle(.tint)
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(RoundedRectangle(cornerRadius: 7).strokeBorder(.tint, lineWidth: 1.5))
        } else if let hotkey {
            HStack(spacing: 4) {
                ForEach(hotkey.labels(keyName: KeyNames.name), id: \.self) { label in
                    Text(label)
                        .fontWeight(.medium)
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 9)
                        .frame(minWidth: 28, minHeight: 28)
                        .background(RoundedRectangle(cornerRadius: 7).fill(.quaternary))
                        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(.quaternary))
                }
            }
            .contentShape(Rectangle())
        } else {
            Text("Set shortcut").foregroundStyle(.secondary).frame(height: 28).contentShape(Rectangle())
        }
    }

    private func begin() {
        capture = HotkeyCapture()
        warning = "Press Delete to remove it, Esc to keep it."
        keys.isPaused = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { event in
            let flags = UInt64(event.modifierFlags.rawValue)
            let input: KeyInput = event.type == .flagsChanged
                ? .flags(flags) : .down(code: event.keyCode, flags: flags, isRepeat: event.isARepeat)
            handle(input)
            return nil
        }
    }

    private func handle(_ input: KeyInput) {
        switch capture?.handle(input) {
        case .captured(let new):
            end()
            hotkey = new
            if other == new {
                other = nil
                warning = "Moved here from the other shortcut."
            }
        case .cleared:
            end()
            hotkey = nil
        case .cancelled: end()
        case .invalid: warning = "Add ⌃, ⌥ or ⌘, or you couldn’t type that key any more."
        case .waiting, nil: break
        }
    }

    private func end() {
        guard capture != nil else { return }
        capture = nil
        warning = nil
        keys.isPaused = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

// MARK: Models

private struct ModelsPage: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            Section {
                ForEach(SpeechModel.allCases) { item in
                    ModelRow(model: model, item: item)
                }
            } footer: {
                Text("Models download once from Hugging Face, then work offline. All are open, under CC BY 4.0.")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct ModelRow: View {
    @Bindable var model: AppModel
    let item: SpeechModel

    private var isSelected: Bool { model.settings.model == item }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Button { model.settings.model = item } label: {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                        .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.name).fontWeight(.medium)
                        Text(item.summary).font(.callout).foregroundStyle(.secondary)
                        if isSelected, case .failed(let reason) = model.modelState {
                            Text(reason).font(.callout).foregroundStyle(.red)
                        }
                    }
                    Spacer(minLength: 12)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            status
        }
        .padding(.vertical, 4)
        .contextMenu {
            Link("View on Hugging Face", destination: item.page)
            if item.isDownloaded {
                Button("Delete Download", role: .destructive) { model.deleteModel(item) }
            }
        }
    }

    @ViewBuilder private var status: some View {
        if isSelected {
            switch model.modelState {
            case .missing: Button("Download \(item.size)") { model.prepareModel(download: true) }
            case .downloading(let fraction):
                HStack(spacing: 8) {
                    ProgressView(value: fraction).frame(width: 70)
                    Text(fraction, format: .percent.precision(.fractionLength(0))).monospacedDigit()
                }
            case .loading:
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Loading").foregroundStyle(.secondary)
                }
            case .ready: Text("Ready").foregroundStyle(.green)
            case .failed: Button("Try Again") { model.prepareModel(download: true) }
            }
        } else {
            Text(item.isDownloaded ? "Downloaded" : item.size).foregroundStyle(.secondary)
        }
    }
}

// MARK: Text

private struct TextPage: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            Section("Cleanup") {
                Toggle(isOn: $model.settings.removeFillers) {
                    Text("Remove filler words")
                    Text("Takes out “um” and “uh” in English.")
                }
                Toggle(isOn: $model.settings.spokenBreaks) {
                    Text("Spoken line breaks")
                    Text("Say “new line” or “new paragraph”.")
                }
                Toggle("Add a space after each dictation", isOn: $model.settings.addSpace)
            }
            Section {
                ForEach($model.settings.replacements) { $item in
                    HStack {
                        TextField("Heard", text: $item.heard, prompt: Text("cube control")).labelsHidden()
                        Image(systemName: "arrow.right").foregroundStyle(.secondary)
                        TextField("Written", text: $item.written, prompt: Text("kubectl")).labelsHidden()
                        Button {
                            model.settings.replacements.removeAll { $0.id == item.id }
                        } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Remove")
                    }
                }
                Button("Add Word") { model.settings.replacements.append(Replacement()) }
            } header: {
                Text("Your words")
            } footer: {
                Text("Fix names and terms the model gets wrong: what it hears, then what you want written.")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: History

private struct HistoryPage: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $model.settings.keepHistory) {
                    Text("Keep recent dictations")
                    Text("The last \(AppModel.historyLimit), stored only on this Mac. Turning this off deletes them.")
                }
            }
            if model.settings.keepHistory {
                Section {
                    if model.history.isEmpty {
                        Text("What you dictate shows up here, in case a paste goes astray.").foregroundStyle(.secondary)
                    }
                    ForEach(model.history) { item in
                        HStack(alignment: .firstTextBaseline) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.text).textSelection(.enabled)
                                Text(item.date, format: .relative(presentation: .named))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button { Paster.copy(item.text) } label: { Image(systemName: "doc.on.doc") }
                                .buttonStyle(.borderless).help("Copy").accessibilityLabel("Copy")
                            Button { model.removeFromHistory(item.id) } label: { Image(systemName: "trash") }
                                .buttonStyle(.borderless).help("Delete").accessibilityLabel("Delete")
                        }
                    }
                    if !model.history.isEmpty {
                        Button("Delete All", role: .destructive, action: model.clearHistory)
                    }
                }
            }
        }
    }
}
