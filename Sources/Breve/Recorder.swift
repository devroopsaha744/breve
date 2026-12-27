import AVFoundation

/// Captures the default microphone as 16 kHz mono samples.
/// All engine work happens on `queue`, because starting audio hardware can block.
final class Recorder: @unchecked Sendable {
    static let sampleRate = 16_000.0

    private let queue = DispatchQueue(label: "breve.recorder", qos: .userInteractive)
    private let lock = NSLock()
    private var samples: [Float] = []
    private var engine: AVAudioEngine?

    /// `onLevel` receives loudness from 0 to 1 on an audio thread.
    func start(onLevel: @escaping @Sendable (Float) -> Void, onFailure: @escaping @Sendable (Error) -> Void) {
        queue.async { [self] in
            stopEngine()
            lock.withLock { samples = [] }
            do { try startEngine(onLevel: onLevel) } catch {
                stopEngine()
                onFailure(error)
            }
        }
    }

    func stop() async -> [Float] {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                stopEngine()
                let recorded = lock.withLock {
                    defer { self.samples = [] }
                    return self.samples
                }
                continuation.resume(returning: recorded)
            }
        }
    }

    private func stopEngine() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
    }

    private func startEngine(onLevel: @escaping @Sendable (Float) -> Void) throws {
        // A new engine each time picks up microphones that were plugged in since.
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let source = input.outputFormat(forBus: 0)
        guard source.sampleRate > 0, source.channelCount > 0,
            let target = AVAudioFormat(
                commonFormat: .pcmFormatFloat32, sampleRate: Self.sampleRate, channels: 1, interleaved: false),
            let converter = AVAudioConverter(from: source, to: target)
        else { throw RecorderError.noMicrophone }

        input.installTap(onBus: 0, bufferSize: 1024, format: source) { [weak self] buffer, _ in
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * target.sampleRate / source.sampleRate) + 32
            guard let self, let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return }
            var consumed = false
            converter.convert(to: output, error: nil) { _, status in
                status.pointee = consumed ? .noDataNow : .haveData
                defer { consumed = true }
                return consumed ? nil : buffer
            }
            guard output.frameLength > 0, let data = output.floatChannelData?[0] else { return }
            let chunk = UnsafeBufferPointer(start: data, count: Int(output.frameLength))
            lock.withLock { self.samples.append(contentsOf: chunk) }

            let power = chunk.reduce(0) { $0 + $1 * $1 } / Float(chunk.count)
            let decibels = 10 * log10(max(power, 1e-9))
            onLevel(min(1, max(0, (decibels + 52) / 40)))
        }
        self.engine = engine
        engine.prepare()
        try engine.start()
    }

    enum RecorderError: LocalizedError {
        case noMicrophone
        var errorDescription: String? { "No microphone found." }
    }
}
