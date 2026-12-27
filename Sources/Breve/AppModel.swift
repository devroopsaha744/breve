import AVFoundation
import AppKit
import BreveCore
import NaturalLanguage
import Observation
import ServiceManagement

struct Settings: Codable, Equatable {
    var hold: Hotkey? = .modifiers([.rightOption])
    var toggle: Hotkey? = .key(code: 49, modifiers: [.option, .shift])
    var model = SpeechModel.clean
    var removeFillers = true
    var spokenBreaks = false
    var addSpace = true
    var playSounds = false
    var keepHistory = true
    var replacements: [Replacement] = []
}

struct Dictation: Codable, Identifiable {
    var id = UUID()
    var date = Date()
    var text: String
}

enum Phase: Equatable {
    case idle, listening, transcribing
    case notice(String)
}

@MainActor @Observable
final class AppModel {
    enum ModelState: Equatable {
        case missing, downloading(Double), loading, ready
        case failed(String)
    }

    static let historyLimit = 100
    static let longestDictation: Duration = .seconds(600)

    var settings: Settings {
        didSet {
            guard settings != oldValue else { return }
            save(settings, to: "settings.json")
            if settings.hold != oldValue.hold { keys.machine.hold = settings.hold }
            if settings.toggle != oldValue.toggle { keys.machine.toggle = settings.toggle }
            if settings.model != oldValue.model { prepareModel(download: false) }
            if !settings.keepHistory { history = [] }
        }
    }
    private(set) var history: [Dictation] {
        didSet { save(history, to: "history.json") }
    }
    private(set) var phase = Phase.idle
    private(set) var level: Float = 0
    private(set) var modelState = ModelState.missing
    private(set) var hasMicrophone = false
    private(set) var hasAccessibility = false

    var isReady: Bool { hasMicrophone && hasAccessibility && modelState == .ready }

    /// Set by the app delegate.
    @ObservationIgnored var showSettings: () -> Void = {}
    @ObservationIgnored let keys: KeyTap
    @ObservationIgnored private let recorder = Recorder()
    @ObservationIgnored private let engine = SpeechEngine()
    @ObservationIgnored private var modelTask: Task<Void, Never>?
    @ObservationIgnored private var lastTranscription: Task<Void, Never>?
    @ObservationIgnored private var timeout: Task<Void, Never>?
    @ObservationIgnored private var noticeTimer: Task<Void, Never>?

    init() {
        let settings = Self.read(Settings.self, from: "settings.json") ?? Settings()
        self.settings = settings
        history = Self.read([Dictation].self, from: "history.json") ?? []
        keys = KeyTap(machine: HotkeyMachine(hold: settings.hold, toggle: settings.toggle))
        keys.onAction = { [weak self] action in
            switch action {
            case .start: self?.start()
            case .finish: self?.finish()
            case .cancel: self?.cancel()
            }
        }
    }

    func launch() {
        prepareModel(download: false)
        // macOS doesn't announce permission changes, so check now and then.
        Task {
            while true {
                refreshPermissions()
                try? await Task.sleep(for: .seconds(1.5))
            }
        }
    }

    // MARK: Permissions

    func refreshPermissions() {
        let microphone = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        let accessibility = AXIsProcessTrusted()
        if microphone != hasMicrophone { hasMicrophone = microphone }
        if accessibility != hasAccessibility { hasAccessibility = accessibility }
        if accessibility { keys.start() } else { keys.stop() }
    }

    /// Shows the system prompts one after the other, so setup doesn't depend on finding our window.
    func askForPermissions() {
        Task {
            if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
                _ = await AVCaptureDevice.requestAccess(for: .audio)
            }
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
            refreshPermissions()
        }
    }

    func requestMicrophone() {
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            Task {
                _ = await AVCaptureDevice.requestAccess(for: .audio)
                refreshPermissions()
            }
        } else {
            openPrivacyPane("Privacy_Microphone")
        }
    }

    func requestAccessibility() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        if !AXIsProcessTrustedWithOptions(options) { openPrivacyPane("Privacy_Accessibility") }
    }

    private func openPrivacyPane(_ name: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(name)")!)
    }

    // MARK: Model

    func prepareModel(download: Bool) {
        let model = settings.model
        modelTask?.cancel()
        let isDownloaded = model.isDownloaded
        guard isDownloaded || download else {
            modelState = .missing
            return
        }
        modelState = isDownloaded ? .loading : .downloading(0)
        modelTask = Task {
            do {
                try await engine.load(model) { fraction in
                    Task { @MainActor [weak self] in
                        guard let self, settings.model == model, case .downloading(let old) = modelState else { return }
                        if fraction >= 1 { modelState = .loading } else if fraction > old { modelState = .downloading(fraction) }
                    }
                }
                guard !Task.isCancelled, settings.model == model else { return }
                modelState = .ready
            } catch {
                guard !Task.isCancelled, settings.model == model else { return }
                modelState = .failed(error.localizedDescription)
            }
        }
    }

    func deleteModel(_ model: SpeechModel) {
        try? FileManager.default.removeItem(at: model.directory)
        Task { await engine.unload(model) }
        if model == settings.model {
            modelTask?.cancel()
            modelState = .missing
        }
    }

    // MARK: Dictation

    func toggleFromMenu() {
        if phase == .listening { finish() } else { start() }
        keys.machine.sync(handsFree: phase == .listening)
    }

    func cancelFromMenu() {
        cancel()
        keys.machine.sync(handsFree: false)
    }

    private func start() {
        guard phase != .listening else { return }
        refreshPermissions()
        guard modelState == .ready else {
            keys.machine.sync(handsFree: false)
            switch modelState {
            case .loading: show("Still loading the model")
            case .downloading: show("Still downloading the model")
            default:
                show("Choose a model first")
                showSettings()
            }
            return
        }
        guard hasMicrophone else {
            keys.machine.sync(handsFree: false)
            show("Breve needs the microphone")
            showSettings()
            return
        }
        noticeTimer?.cancel()
        level = 0
        phase = .listening
        play("Pop")
        recorder.start(
            onLevel: { value in Task { @MainActor [weak self] in self?.level = value } },
            onFailure: { error in
                Task { @MainActor [weak self] in
                    guard let self, phase == .listening else { return }
                    end()
                    keys.machine.sync(handsFree: false)
                    show(error.localizedDescription)
                }
            })
        timeout = Task {
            try? await Task.sleep(for: Self.longestDictation)
            guard !Task.isCancelled else { return }
            finish()
            keys.machine.sync(handsFree: false)
        }
    }

    /// Leaves the key machine alone: it has already moved on when a key ended the dictation.
    private func end() {
        timeout?.cancel()
        phase = .idle
        level = 0
    }

    private func cancel() {
        guard phase == .listening else { return }
        end()
        Task { _ = await recorder.stop() }
    }

    private func finish() {
        guard phase == .listening else { return }
        end()
        phase = .transcribing
        let polish = settings
        let previous = lastTranscription
        // Enqueue the stop now, so a new recording can't start before this one is collected.
        let recording = Task { await recorder.stop() }
        lastTranscription = Task {
            await previous?.value
            let samples = await recording.value
            do {
                let raw = try await engine.transcribe(samples)
                deliver(Self.polish(raw, with: polish))
            } catch {
                if phase == .transcribing { show(error.localizedDescription) }
            }
        }
    }

    private func deliver(_ text: String) {
        guard !text.isEmpty else {
            if phase == .transcribing { show("Didn’t catch that") }
            return
        }
        if settings.keepHistory {
            history = Array(([Dictation(text: text)] + history).prefix(Self.historyLimit))
        }
        let pasted = Paster.insert(settings.addSpace && !text.hasSuffix("\n") ? text + " " : text)
        play("Tink")
        guard phase == .transcribing else { return }
        if pasted { phase = .idle } else { show("Copied. Press ⌘V to paste") }
    }

    nonisolated static func polish(_ raw: String, with settings: Settings) -> String {
        let isEnglish = settings.model == .clean || NLLanguageRecognizer.dominantLanguage(for: raw) == .english
        return TextPolish(
            removeFillers: settings.removeFillers && isEnglish,
            spokenBreaks: settings.spokenBreaks,
            replacements: settings.replacements
        ).apply(to: raw)
    }

    private func show(_ message: String) {
        phase = .notice(message)
        noticeTimer?.cancel()
        noticeTimer = Task {
            try? await Task.sleep(for: .seconds(2.2))
            if !Task.isCancelled, case .notice = phase { phase = .idle }
        }
    }

    private func play(_ sound: String) {
        if settings.playSounds { NSSound(named: sound)?.play() }
    }

    // MARK: History and storage

    func clearHistory() { history = [] }
    func removeFromHistory(_ id: UUID) { history.removeAll { $0.id == id } }

    var opensAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set { try? newValue ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister() }
    }

    private func save(_ value: some Encodable, to file: String) {
        try? FileManager.default.createDirectory(at: AppPaths.support, withIntermediateDirectories: true)
        try? JSONEncoder().encode(value).write(to: AppPaths.support.appending(path: file), options: .atomic)
    }

    private static func read<T: Decodable>(_ type: T.Type, from file: String) -> T? {
        guard let data = try? Data(contentsOf: AppPaths.support.appending(path: file)) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
