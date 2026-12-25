import AVFoundation

/// Short synthesised tones, so there are no audio files to license or load.
@MainActor
final class SoundEffects {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var buffers: [GameEvent: AVAudioPCMBuffer] = [:]

    var volume: Float = 0.7

    init() {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1) else { return }
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        let tones: [GameEvent: (start: Float, end: Float, seconds: Float)] = [
            .throwBall: (240, 420, 0.12), .bounce: (130, 80, 0.09), .score: (660, 990, 0.18),
            .miss: (200, 130, 0.2), .finished: (520, 1040, 0.6),
        ]
        for (event, tone) in tones {
            let count = AVAudioFrameCount(tone.seconds * 44_100)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count),
                  let samples = buffer.floatChannelData?[0] else { continue }
            buffer.frameLength = count
            var phase: Float = 0
            for i in 0..<Int(count) {
                let t = Float(i) / Float(count)
                phase += (tone.start + (tone.end - tone.start) * t) / 44_100 * 2 * .pi
                samples[i] = sin(phase) * (1 - t) * min(Float(i) / 200, 1) * 0.4
            }
            buffers[event] = buffer
        }
    }

    func play(_ event: GameEvent) {
        guard volume > 0, let buffer = buffers[event] else { return }
        if !engine.isRunning {
            try? AVAudioSession.sharedInstance().setCategory(.ambient)
            guard (try? engine.start()) != nil else { return }
        }
        player.volume = volume
        player.scheduleBuffer(buffer, at: nil, options: .interrupts)
        player.play()
    }

    func stop() {
        player.stop()
        engine.stop()
    }
}
