import UIKit
import WebKit

/// A real web page shown on a panel in VR. The page is rendered offscreen and its pixels are
/// copied into a texture; pointing and pinching become taps, two-finger input becomes scrolling.
@MainActor
final class WebSurface: NSObject, ObservableObject, WKNavigationDelegate {
    /// Panel resolution. Kept modest: every pixel is drawn twice per frame.
    static let size = CGSize(width: 1024, height: 576)

    @Published private(set) var title = "Browser"
    @Published private(set) var currentURL = ""
    @Published private(set) var progress: Double = 0
    @Published private(set) var isLoading = false
    let webView: WKWebView

    private let painter: UIView
    private var texture: MTLTexture?
    private var lastPaint = 0.0
    private var loadProgress: Float = 0

    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        webView = WKWebView(frame: CGRect(origin: .zero, size: Self.size), configuration: configuration)
        painter = UIView(frame: CGRect(origin: .zero, size: Self.size))
        super.init()
        webView.navigationDelegate = self
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.backgroundColor = .black
        painter.addSubview(webView)
        // Keep the page out of sight but inside a live window, so it keeps rendering.
        painter.isHidden = false
        painter.alpha = 0.01
    }

    /// Hosts the offscreen view in the key window; without a window WebKit stops painting.
    func attach() {
        guard painter.superview == nil,
              let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let window = scene.windows.first else { return }
        window.addSubview(painter)
        painter.isUserInteractionEnabled = false
    }

    func open(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let looksLikeURL = trimmed.contains(".") && !trimmed.contains(" ")
        let url = looksLikeURL ? "https://\(trimmed)" : "https://duckduckgo.com/?q=\(trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")"
        guard let target = URL(string: url) else { return }
        load(target)
    }

    func load(_ url: URL) {
        webView.load(URLRequest(url: url, timeoutInterval: 30))
    }

    func openHome() { load(URL(string: "https://duckduckgo.com")!) }
    func back() { if webView.canGoBack { webView.goBack() } }
    func forward() { if webView.canGoForward { webView.goForward() } }
    func reload() { webView.reload() }

    /// A tap at a point on the panel, in 0...1 coordinates from the top left.
    func tap(x: Float, y: Float) {
        let point = CGPoint(x: CGFloat(x) * Self.size.width, y: CGFloat(y) * Self.size.height)
        let script = "document.elementFromPoint(\(Int(point.x)), \(Int(point.y)))?.click && " +
            "document.elementFromPoint(\(Int(point.x)), \(Int(point.y))).click();"
        webView.evaluateJavaScript(script)
    }

    func scroll(_ dy: CGFloat) {
        webView.evaluateJavaScript("window.scrollBy(0, \(Int(dy)))")
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        isLoading = true
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isLoading = false
        title = webView.title ?? "Browser"
        currentURL = webView.url?.absoluteString ?? ""
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        isLoading = false
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        isLoading = false
    }

    /// Copies the page into a texture, at most 20 times a second.
    func texture(for device: MTLDevice, now: Double) -> MTLTexture? {
        guard now - lastPaint > 0.05, webView.bounds.width > 1 else { return texture }
        lastPaint = now
        let renderer = UIGraphicsImageRenderer(size: Self.size)
        let image = renderer.image { [webView] context in
            webView.layer.render(in: context.cgContext)
        }
        guard let cg = image.cgImage else { return texture }
        let width = cg.width, height = cg.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                                          | CGBitmapInfo.byteOrder32Little.rawValue) else { return texture }
        context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
        if texture == nil {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
            descriptor.usage = .shaderRead
            texture = device.makeTexture(descriptor: descriptor)
        }
        texture?.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0,
                         withBytes: pixels, bytesPerRow: width * 4)
        return texture
    }

    func close() {
        webView.stopLoading()
        painter.removeFromSuperview()
    }
}
