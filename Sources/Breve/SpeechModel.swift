import CoreML
import FluidAudio
import Foundation

/// The open models Breve offers. All run on this Mac.
enum SpeechModel: String, CaseIterable, Identifiable, Codable {
    case clean, light, world

    var id: String { rawValue }

    var name: String {
        switch self {
        case .clean: "Bark 3.0 Clean"
        case .light: "Parakeet Redux"
        case .world: "Parakeet Ultra"
        }
    }

    var summary: String {
        switch self {
        case .clean: "English. Drops ums, repeats and false starts as it listens."
        case .light: "The smallest. 25 European languages, slightly less accurate."
        case .world: "The most accurate. 25 European languages."
        }
    }

    var size: String {
        switch self {
        case .clean: "430 MB"
        case .light: "220 MB"
        case .world: "630 MB"
        }
    }

    var page: URL {
        switch self {
        case .clean: URL(string: "https://huggingface.co/FluidInference/bark-3.0-coreml")!
        case .light: URL(string: "https://huggingface.co/FluidInference/parakeet-redux-coreml")!
        case .world: URL(string: "https://huggingface.co/FluidInference/parakeet-ultra-coreml")!
        }
    }

    var version: AsrModelVersion {
        switch self {
        case .clean: .bark3Clean
        case .light: .redux
        case .world: .ultra
        }
    }

    /// Redux takes minutes to compile for the Neural Engine on first load; the GPU takes about a second.
    var encoderUnits: MLComputeUnits? { self == .light ? .cpuAndGPU : nil }

    var directory: URL {
        AppPaths.support.appending(path: "Models")
            .appending(path: AsrModels.defaultCacheDirectory(for: version).lastPathComponent)
    }

    var isDownloaded: Bool { AsrModels.modelsExist(at: directory, version: version) }
}

enum AppPaths {
    static let support = URL.applicationSupportDirectory.appending(path: "Breve")
}

/// Owns the loaded model and runs one transcription at a time.
actor SpeechEngine {
    private var manager: AsrManager?
    private(set) var loaded: SpeechModel?

    func load(_ model: SpeechModel, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws {
        guard loaded != model else { return }
        let models = try await AsrModels.downloadAndLoad(
            to: model.directory,
            version: model.version,
            encoderComputeUnits: model.encoderUnits,
            progressHandler: { progress($0.fractionCompleted) })
        let next = AsrManager(config: .default)
        try await next.loadModels(models)
        // The user may have picked another model while this one loaded.
        try Task.checkCancellation()
        manager = next
        loaded = model
    }

    func unload(_ model: SpeechModel) {
        if loaded == model {
            manager = nil
            loaded = nil
        }
    }

    /// `samples` must be 16 kHz mono.
    func transcribe(_ samples: [Float]) async throws -> String {
        guard let manager else { throw EngineError.notReady }
        // A quarter second of silence first is how Bark was evaluated, and it helps when speech starts
        // at once. Clips under about a second are rejected, so short words get silence after them too.
        let lead = [Float](repeating: 0, count: 4_000)
        let padded = lead + samples + [Float](repeating: 0, count: max(0, 20_000 - samples.count))
        var state = TdtDecoderState.make(decoderLayers: await manager.decoderLayerCount)
        return try await manager.transcribe(padded, decoderState: &state).text
    }

    enum EngineError: LocalizedError {
        case notReady
        var errorDescription: String? { "The speech model isn’t ready yet." }
    }
}
