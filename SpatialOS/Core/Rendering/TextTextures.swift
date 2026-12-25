import Metal
import UIKit

/// Draws each string once into a one-channel coverage texture and reuses it.
@MainActor
final class TextTextures {
    struct Entry {
        let texture: MTLTexture
        let aspect: Float
    }

    private let device: MTLDevice
    private var cache: [String: Entry] = [:]
    private let font = UIFont.systemFont(ofSize: 56, weight: .semibold)

    init(device: MTLDevice) { self.device = device }

    func entry(_ text: String) -> Entry? {
        if let found = cache[text] { return found }
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.white]
        let size = (text as NSString).size(withAttributes: attributes)
        let width = min(Int(size.width.rounded(.up)) + 8, 2048), height = Int(size.height.rounded(.up))
        guard width > 8, height > 0,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        UIGraphicsPushContext(context)
        (text as NSString).draw(at: CGPoint(x: 4, y: 0), withAttributes: attributes)
        UIGraphicsPopContext()

        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r8Unorm, width: width, height: height, mipmapped: false)
        guard let data = context.data, let texture = device.makeTexture(descriptor: desc) else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0,
                        withBytes: data, bytesPerRow: width)
        if cache.count > 96 { cache.removeAll() } // scores and timers make new strings
        let made = Entry(texture: texture, aspect: Float(width) / Float(height))
        cache[text] = made
        return made
    }
}
