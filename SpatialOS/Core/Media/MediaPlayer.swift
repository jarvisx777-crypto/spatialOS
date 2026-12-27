import AVFoundation
import CoreGraphics
import Metal

/// The cinema: a flat or curved 2D screen, or a full 360-degree sphere mapped from an
/// equirectangular video. Screen pixels go into a texture the stereo renderer draws.
@MainActor
final class MediaPlayer: NSObject, ObservableObject {
    enum Projection: String, CaseIterable {
        case flat = "Flat screen", curved = "Curved screen", sphere = "360° sphere"

        var title: String { rawValue }
    }

    @Published private(set) var isReady = false
    @Published private(set) var size = CGSize(width: 16, height: 9)
    @Published private(set) var duration: Double = 0
    @Published var isPlaying = false
    @Published var volume: Float = 0.8 {
        didSet { player.volume = volume }
    }
    let projection: Projection

    private let player = AVPlayer()
    private var output: AVPlayerItemVideoOutput?
    private var texture: MTLTexture?

    init(projection: Projection) {
        self.projection = projection
        super.init()
        player.actionAtItemEnd = .pause
    }

    func open(_ url: URL) {
        let item = AVPlayerItem(url: url)
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        ])
        item.add(output)
        self.output = output
        player.replaceCurrentItem(with: item)
        player.volume = volume
        Task { @MainActor in
            let duration = (try? await item.asset.load(.duration)) ?? .zero
            self.duration = duration.seconds
            let tracks = (try? await item.asset.loadTracks(withMediaType: .video)) ?? []
            if let track = tracks.first,
               let natural = try? await track.load(.naturalSize),
               let transform = try? await track.load(.preferredTransform) {
                let turned = natural.applying(transform)
                size = CGSize(width: abs(turned.width), height: abs(turned.height))
            }
            isReady = true
            play()
        }
    }

    func play() {
        player.play()
        isPlaying = true
    }

    func pause() {
        player.pause()
        isPlaying = false
    }

    func toggle() { isPlaying ? pause() : play() }

    func seek(to fraction: Double) {
        let target = CMTime(seconds: duration * fraction.clamped(to: 0...1), preferredTimescale: 600)
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    var progress: Double {
        guard duration > 0 else { return 0 }
        return (player.currentTime().seconds / duration).clamped(to: 0...1)
    }

    func stop() {
        player.pause()
        player.replaceCurrentItem(with: nil)
    }

    /// Copies the newest frame into a texture, or keeps the last one if no frame is ready.
    func texture(for device: MTLDevice) -> MTLTexture? {
        guard let output else { return nil }
        let time = player.currentTime()
        guard output.hasNewPixelBuffer(forItemTime: time),
              let buffer = output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) else {
            return texture
        }
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
        let cache = Self.cache(device)
        var image: CVMetalTexture?
        guard CVMetalTextureCacheCreateTextureFromImage(kCFAllocatorDefault, cache, buffer, nil,
                                                        .bgra8Unorm, width, height, 0, &image) == kCVReturnSuccess,
              let image, let made = CVMetalTextureGetTexture(image) else { return texture }
        texture = made // the buffer is released when the last frame that used it finishes
        return made
    }

    /// One cache per device; creating one every frame would leak.
    private static var caches: [ObjectIdentifier: CVMetalTextureCache] = [:]
    private static func cache(_ device: MTLDevice) -> CVMetalTextureCache {
        if let found = caches[ObjectIdentifier(device as AnyObject)] { return found }
        var made: CVMetalTextureCache?
        CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &made)
        caches[ObjectIdentifier(device as AnyObject)] = made
        return made!
    }
}
