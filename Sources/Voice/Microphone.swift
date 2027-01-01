@preconcurrency import AVFoundation

/// Yields 16 kHz mono PCM in memory. Deliberately not main-actor isolated: the tap runs on the audio thread.
final class Microphone {
    private let engine = AVAudioEngine()
    private let chunks: AsyncStream<Data>.Continuation
    private var stopped = false

    init(_ chunks: AsyncStream<Data>.Continuation) throws {
        self.chunks = chunks
        let input = engine.inputNode
        let source = input.outputFormat(forBus: 0)
        guard source.sampleRate > 0, source.channelCount > 0,
              let target = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: Double(VoiceAPI.sampleRate),
                                         channels: 1, interleaved: true),
              let converter = AVAudioConverter(from: source, to: target)
        else { throw VoiceFailure.microphoneUnavailable }

        input.installTap(onBus: 0, bufferSize: AVAudioFrameCount(source.sampleRate / 10), format: source) { buffer, _ in
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * target.sampleRate / source.sampleRate) + 16
            guard let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return }
            nonisolated(unsafe) var pending: AVAudioPCMBuffer? = buffer
            var error: NSError?
            converter.convert(to: output, error: &error) { _, status in
                defer { pending = nil }
                status.pointee = pending == nil ? .noDataNow : .haveData
                return pending
            }
            guard error == nil, output.frameLength > 0, let samples = output.int16ChannelData else { return }
            chunks.yield(Data(bytes: samples[0], count: Int(output.frameLength) * 2))
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            throw VoiceFailure.microphoneUnavailable
        }
    }

    func stop() {
        guard !stopped else { return }
        stopped = true
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        chunks.finish()
    }
}
