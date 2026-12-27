import MetalKit
import simd

enum RendererError: LocalizedError {
    case noMetal, resource(String)

    var errorDescription: String? {
        switch self {
        case .noMetal: return "This device does not support Metal."
        case .resource(let name): return "Could not create the \(name)."
        }
    }
}

/// Mirrors `EyeUniforms` in Shaders.metal.
private struct EyeUniforms {
    var projection: simd_float4x4
    var eyeFromWorld: simd_float4x4
    var eyeFromHead: simd_float4x4
    var params: SIMD4<Float>
    var camera: SIMD4<Float>
}

/// Mirrors `SkyUniforms` in Shaders.metal.
private struct SkyUniforms {
    var worldFromHead: simd_float4x4
    var frustum: SIMD4<Float>
    var params: SIMD4<Float>
}

/// Mirrors `DistortUniforms` in Shaders.metal.
private struct DistortUniforms {
    var lens: SIMD4<Float>
    var frustum: SIMD4<Float>
    var coeffs: SIMD4<Float>
}

/// Mirrors `OverlayVertex` in Shaders.metal.
private struct OverlayVertex {
    var position: SIMD4<Float>
    var uv: SIMD4<Float>
    var color: SIMD4<Float>
    var shape = SIMD4<Float>(0, 0, 0, 0)
    var edge = SIMD4<Float>(0, 0, 0, 0)
}

/// Two passes per frame:
/// 1. Draw the scene once per eye, side by side, into one offscreen texture.
/// 2. Warp each eye onto its half of the panel to cancel the lens distortion.
@MainActor
final class StereoRenderer {
    static let colorFormat = MTLPixelFormat.bgra8Unorm_srgb
    private static let depthFormat = MTLPixelFormat.depth32Float
    private static let samples = 4
    private static let maxFramesInFlight = 3

    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let scenePipeline: MTLRenderPipelineState
    private let distortPipeline: MTLRenderPipelineState
    private let depthState: MTLDepthStencilState
    private let overlayPipeline: MTLRenderPipelineState
    private let skyPipeline: MTLRenderPipelineState
    private let surfaces: [MTLTexture]
    private let blank: MTLTexture
    private var sky: (place: Surroundings, texture: MTLTexture)?
    private let overlayDepthState: MTLDepthStencilState
    private let sceneBuffers: [SceneKind: (buffer: MTLBuffer, count: Int)]
    /// One per frame in flight, so the CPU never overwrites what the GPU is reading.
    private let dynamicBuffers: [MTLBuffer]
    private var dynamicIndex = 0
    private static let maxDynamicVertices = 160_000
    private let text: TextTextures
    private let inFlight = DispatchSemaphore(value: StereoRenderer.maxFramesInFlight)

    private struct EyeTargets {
        let width: Int, height: Int // one eye
        let color: MTLTexture, multisample: MTLTexture, depth: MTLTexture
    }
    private var targets: EyeTargets?

    var onGPUTime: (@MainActor (Double) -> Void)?

    init(device: MTLDevice? = MTLCreateSystemDefaultDevice()) throws {
        guard let device else { throw RendererError.noMetal }
        guard let queue = device.makeCommandQueue() else { throw RendererError.resource("command queue") }
        guard let library = device.makeDefaultLibrary() else { throw RendererError.resource("shader library") }
        self.device = device
        self.queue = queue

        let scene = MTLRenderPipelineDescriptor()
        scene.label = "Scene"
        scene.vertexFunction = library.makeFunction(name: "sceneVertex")
        scene.fragmentFunction = library.makeFunction(name: "sceneFragment")
        scene.colorAttachments[0].pixelFormat = Self.colorFormat
        scene.depthAttachmentPixelFormat = Self.depthFormat
        scene.rasterSampleCount = Self.samples
        scenePipeline = try device.makeRenderPipelineState(descriptor: scene)

        let distort = MTLRenderPipelineDescriptor()
        distort.label = "Lens distortion"
        distort.vertexFunction = library.makeFunction(name: "distortVertex")
        distort.fragmentFunction = library.makeFunction(name: "distortFragment")
        distort.colorAttachments[0].pixelFormat = Self.colorFormat
        distortPipeline = try device.makeRenderPipelineState(descriptor: distort)

        let depth = MTLDepthStencilDescriptor()
        depth.depthCompareFunction = .lessEqual
        depth.isDepthWriteEnabled = true
        guard let depthState = device.makeDepthStencilState(descriptor: depth) else {
            throw RendererError.resource("depth state")
        }
        self.depthState = depthState

        let label = MTLRenderPipelineDescriptor()
        label.label = "Overlay"
        label.vertexFunction = library.makeFunction(name: "overlayVertex")
        label.fragmentFunction = library.makeFunction(name: "overlayFragment")
        label.colorAttachments[0].pixelFormat = Self.colorFormat
        label.colorAttachments[0].isBlendingEnabled = true
        label.colorAttachments[0].sourceRGBBlendFactor = .one
        label.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
        label.depthAttachmentPixelFormat = Self.depthFormat
        label.rasterSampleCount = Self.samples
        overlayPipeline = try device.makeRenderPipelineState(descriptor: label)

        let skyDescriptor = MTLRenderPipelineDescriptor()
        skyDescriptor.label = "Sky"
        skyDescriptor.vertexFunction = library.makeFunction(name: "skyVertex")
        skyDescriptor.fragmentFunction = library.makeFunction(name: "skyFragment")
        skyDescriptor.colorAttachments[0].pixelFormat = Self.colorFormat
        skyDescriptor.depthAttachmentPixelFormat = Self.depthFormat
        skyDescriptor.rasterSampleCount = Self.samples
        skyPipeline = try device.makeRenderPipelineState(descriptor: skyDescriptor)

        surfaces = try ["tex-court", "tex-wood", "tex-clay"].map { try StereoRenderer.load($0, device: device) }
        let white = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: 1, height: 1,
                                                             mipmapped: false)
        guard let blank = device.makeTexture(descriptor: white) else { throw RendererError.resource("texture") }
        var full: UInt8 = 255
        blank.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &full, bytesPerRow: 1)
        self.blank = blank

        depth.isDepthWriteEnabled = false
        guard let overlayDepthState = device.makeDepthStencilState(descriptor: depth) else {
            throw RendererError.resource("text depth state")
        }
        self.overlayDepthState = overlayDepthState

        var scenes: [SceneKind: (buffer: MTLBuffer, count: Int)] = [:]
        for kind in SceneKind.allCases {
            let vertices = CalibrationScene.build(kind).vertices
            guard let buffer = device.makeBuffer(
                bytes: vertices, length: vertices.count * MemoryLayout<SceneVertex>.stride,
                options: .storageModeShared) else { throw RendererError.resource("vertex buffer") }
            scenes[kind] = (buffer, vertices.count)
        }
        sceneBuffers = scenes
        dynamicBuffers = try (0..<StereoRenderer.maxFramesInFlight).map { _ in
            guard let b = device.makeBuffer(length: StereoRenderer.maxDynamicVertices * MemoryLayout<SceneVertex>.stride,
                                            options: .storageModeShared)
            else { throw RendererError.resource("dynamic vertex buffer") }
            return b
        }
        text = TextTextures(device: device)
    }

    private static func load(_ name: String, device: MTLDevice) throws -> MTLTexture {
        guard let url = Bundle.main.url(forResource: name, withExtension: "jpg")
                ?? Bundle.main.url(forResource: name, withExtension: "jpg", subdirectory: "Environments")
        else { throw RendererError.resource("image \(name)") }
        return try MTKTextureLoader(device: device).newTexture(URL: url, options: [
            .SRGB: true, .generateMipmaps: true,
            .textureUsage: NSNumber(value: MTLTextureUsage.shaderRead.rawValue),
            .textureStorageMode: NSNumber(value: MTLStorageMode.private.rawValue),
        ])
    }

    /// Only the surroundings on screen are kept in memory.
    private func skyTexture(_ place: Surroundings?) -> MTLTexture? {
        guard let place else { return nil }
        if let sky, sky.place == place { return sky.texture }
        sky = nil
        guard let texture = try? Self.load(place.imageName, device: device) else { return nil }
        sky = (place, texture)
        return texture
    }

    /// Content drawn by the scene pass: surfaces for video and web panels.
    var videoTexture: MTLTexture?
    var webTexture: MTLTexture?

    func draw(in view: MTKView, optics: StereoOptics, head: simd_quatf, dwell: Float, scale: Float,
              scene: SceneKind, canvas: Canvas) {
        inFlight.wait()
        guard let commands = queue.makeCommandBuffer() else {
            inFlight.signal()
            return
        }
        let semaphore = inFlight
        let report = onGPUTime
        commands.addCompletedHandler { buffer in
            semaphore.signal()
            let time = buffer.gpuEndTime - buffer.gpuStartTime
            DispatchQueue.main.async { report?(time) }
        }
        // The drawable is requested as late as possible, after the eye pass is encoded.
        if encodeEyes(commands, optics: optics, head: head, dwell: dwell, scale: scale,
                      scene: scene, canvas: canvas),
           let drawable = view.currentDrawable {
            encodeDistortion(commands, optics: optics, output: drawable.texture)
            commands.present(drawable)
        }
        commands.commit()
    }

    /// Runs the same two passes into a texture the CPU can read. Used by the tests.
    func snapshot(optics: StereoOptics, head: simd_quatf, scale: Float = 1,
                  scene: SceneKind = .calibration, canvas: Canvas = Canvas(),
                  video: MTLTexture? = nil, web: MTLTexture? = nil) throws -> MTLTexture {
        videoTexture = video
        webTexture = web
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: Self.colorFormat, width: Int(optics.display.widthPx),
            height: Int(optics.display.heightPx), mipmapped: false)
        desc.usage = [.renderTarget, .shaderRead]
        desc.storageMode = .shared
        guard let output = device.makeTexture(descriptor: desc), let commands = queue.makeCommandBuffer(),
              encodeEyes(commands, optics: optics, head: head, dwell: 0, scale: scale,
                         scene: scene, canvas: canvas)
        else { throw RendererError.resource("snapshot") }
        encodeDistortion(commands, optics: optics, output: output)
        commands.commit()
        commands.waitUntilCompleted()
        if let error = commands.error { throw error }
        return output
    }

    private func encodeEyes(_ commands: MTLCommandBuffer, optics: StereoOptics, head: simd_quatf,
                            dwell: Float, scale: Float, scene: SceneKind, canvas: Canvas) -> Bool {
        let size = optics.eyeTextureSize(scale: scale)
        guard let targets = eyeTargets(width: size.width, height: size.height) else { return false }

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = targets.multisample
        pass.colorAttachments[0].resolveTexture = targets.color
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .multisampleResolve
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0.0035, green: 0.004, blue: 0.009, alpha: 1)
        pass.depthAttachment.texture = targets.depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .dontCare
        pass.depthAttachment.clearDepth = 1
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return false }
        encoder.label = "Eyes"
        let fixed = sceneBuffers[scene]
        dynamicIndex = (dynamicIndex + 1) % dynamicBuffers.count
        let dynamic = dynamicBuffers[dynamicIndex]
        let dynamicCount = min(canvas.mesh.vertices.count, Self.maxDynamicVertices) / 3 * 3
        canvas.mesh.vertices.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress, dynamicCount > 0 else { return }
            dynamic.contents().copyMemory(from: base, byteCount: dynamicCount * MemoryLayout<SceneVertex>.stride)
        }
        let floorToEyes = simd_float4x4.translation(SIMD3(0, -CalibrationScene.eyeHeight, 0))
        let overlays = overlayQuads(canvas)
        let headFromWorld = simd_float4x4(head.inverse) * floorToEyes
        for eye in Eye.allCases {
            let x = eye.rawValue * targets.width
            encoder.setViewport(MTLViewport(originX: Double(x), originY: 0, width: Double(targets.width),
                                            height: Double(targets.height), znear: 0, zfar: 1))
            encoder.setScissorRect(MTLScissorRect(x: x, y: 0, width: targets.width, height: targets.height))
            let eyeFromHead = optics.eyeFromHead(eye)
            let photo = skyTexture(canvas.surroundings)
            let turn = canvas.surroundings?.turn ?? 0
            let worldFromEye = (eyeFromHead * headFromWorld).inverse
            var uniforms = EyeUniforms(projection: optics.projection(eye),
                                       eyeFromWorld: eyeFromHead * headFromWorld,
                                       eyeFromHead: eyeFromHead,
                                       params: SIMD4(dwell, turn, photo == nil ? 0 : 1, 0),
                                       camera: worldFromEye.columns.3)
            if let photo {
                let f = optics.frustum(eye)
                var sky = SkyUniforms(worldFromHead: simd_float4x4(head),
                                      frustum: SIMD4(f.left, f.right, f.bottom, f.top),
                                      params: SIMD4(turn, 0, 0, 0))
                encoder.setRenderPipelineState(skyPipeline)
                encoder.setDepthStencilState(overlayDepthState)
                encoder.setVertexBytes(&sky, length: MemoryLayout<SkyUniforms>.stride, index: 0)
                encoder.setFragmentBytes(&sky, length: MemoryLayout<SkyUniforms>.stride, index: 0)
                encoder.setFragmentTexture(photo, index: 0)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            }
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<EyeUniforms>.stride, index: 1)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<EyeUniforms>.stride, index: 1)
            encoder.setRenderPipelineState(scenePipeline)
            encoder.setDepthStencilState(depthState)
            for (index, texture) in surfaces.enumerated() {
                encoder.setFragmentTexture(texture, index: index)
            }
            encoder.setFragmentTexture(photo ?? blank, index: 3)
            encoder.setFragmentTexture(videoTexture ?? blank, index: 4)
            encoder.setFragmentTexture(webTexture ?? blank, index: 5)
            if let fixed {
                encoder.setVertexBuffer(fixed.buffer, offset: 0, index: 0)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: fixed.count)
            }
            if dynamicCount > 0 {
                encoder.setVertexBuffer(dynamic, offset: 0, index: 0)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: dynamicCount)
            }
            encoder.setRenderPipelineState(overlayPipeline)
            encoder.setDepthStencilState(overlayDepthState)
            for (vertices, texture) in overlays {
                encoder.setVertexBytes(vertices, length: vertices.count * MemoryLayout<OverlayVertex>.stride,
                                       index: 0)
                encoder.setFragmentTexture(texture, index: 0)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: vertices.count)
            }
        }
        encoder.endEncoding()
        return true
    }

    /// Shadows, then panels, then text: back to front, none of them writing depth.
    private func overlayQuads(_ canvas: Canvas) -> [([OverlayVertex], MTLTexture)] {
        var shadows: [([OverlayVertex], MTLTexture)] = []
        var panels: [([OverlayVertex], MTLTexture)] = []
        var words: [([OverlayVertex], MTLTexture)] = []
        for s in canvas.shadows {
            let black = OverlayVertex(position: .zero, uv: SIMD4(0, 0, 2, 0), color: SIMD4(0, 0, 0, s.strength))
            let flat = quad(s.center, SIMD3(s.radius, 0, 0), SIMD3(0, 0, -s.radius), base: black,
                            low: SIMD2(-1, -1), high: SIMD2(1, 1))
            shadows.append((flat, blank))
        }
        func panel(_ p: Panel) {
            let half = SIMD2(simd_length(p.right), simd_length(p.up))
            var base = OverlayVertex(position: .zero, uv: SIMD4(0, 0, 1, 0), color: p.color)
            base.shape = SIMD4(half.x, half.y, min(p.radius, min(half.x, half.y)), p.edgeWidth)
            base.edge = p.edge
            panels.append((quad(p.center, p.right, p.up, base: base, low: -half, high: half), blank))
        }
        canvas.panels.forEach(panel)
        for label in canvas.labels {
            guard let entry = text.entry(label.text) else { continue }
            let axes = facingAxes(label.center)
            let right = axes.right * (label.height * entry.aspect / 2)
            let up = axes.up * (label.height / 2)
            if label.plate {
                let pad = label.height * 0.35
                panel(Panel(center: label.center - axes.normal * 0.012,
                            right: right + axes.right * pad, up: up + axes.up * (pad * 0.35),
                            color: SIMD4(1, 1, 1, 0.94), radius: 0))
            }
            let base = OverlayVertex(position: .zero, uv: .zero, color: SIMD4(label.color, 1))
            // Texture rows run downwards.
            words.append((quad(label.center, right, up, base: base, low: SIMD2(0, 1), high: SIMD2(1, 0)),
                          entry.texture))
        }
        return shadows + panels + words
    }

    private func quad(_ center: SIMD3<Float>, _ right: SIMD3<Float>, _ up: SIMD3<Float>,
                      base: OverlayVertex, low: SIMD2<Float>, high: SIMD2<Float>) -> [OverlayVertex] {
        func corner(_ x: Float, _ y: Float) -> OverlayVertex {
            var v = base
            v.position = SIMD4(center + right * x + up * y, 1)
            v.uv.x = x < 0 ? low.x : high.x
            v.uv.y = y < 0 ? low.y : high.y
            return v
        }
        let a = corner(-1, 1), b = corner(-1, -1), c = corner(1, -1), d = corner(1, 1)
        return [a, b, c, a, c, d]
    }

    private func encodeDistortion(_ commands: MTLCommandBuffer, optics: StereoOptics, output: MTLTexture) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = output
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        guard let targets, let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.label = "Lens distortion"
        encoder.setRenderPipelineState(distortPipeline)
        encoder.setFragmentTexture(targets.color, index: 0)

        let half = output.width / 2
        for eye in Eye.allCases {
            let x = eye.rawValue * half
            encoder.setViewport(MTLViewport(originX: Double(x), originY: 0, width: Double(half),
                                            height: Double(output.height), znear: 0, zfar: 1))
            encoder.setScissorRect(MTLScissorRect(x: x, y: 0, width: half, height: output.height))
            let c = optics.lensCenterPx(eye), f = optics.frustum(eye)
            var uniforms = DistortUniforms(
                lens: SIMD4(c.x, c.y, optics.pixelsPerTangent, Float(eye.rawValue)),
                frustum: SIMD4(f.left, f.top, f.width, f.height),
                coeffs: SIMD4(optics.settings.k1, optics.settings.k2, 0, 0))
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<DistortUniforms>.stride, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        encoder.endEncoding()
    }

    private func eyeTargets(width: Int, height: Int) -> EyeTargets? {
        if let targets, targets.width == width, targets.height == height { return targets }

        func texture(_ format: MTLPixelFormat, multisampled: Bool) -> MTLTexture? {
            let d = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: format, width: width * 2, height: height, mipmapped: false)
            d.storageMode = .private
            d.usage = multisampled ? .renderTarget : [.renderTarget, .shaderRead]
            if multisampled {
                d.textureType = .type2DMultisample
                d.sampleCount = Self.samples
                #if !targetEnvironment(simulator)
                d.storageMode = .memoryless // lives only in tile memory
                #endif
            }
            return device.makeTexture(descriptor: d)
        }
        guard let color = texture(Self.colorFormat, multisampled: false),
              let multisample = texture(Self.colorFormat, multisampled: true),
              let depth = texture(Self.depthFormat, multisampled: true) else { return nil }
        let made = EyeTargets(width: width, height: height, color: color, multisample: multisample, depth: depth)
        targets = made
        return made
    }
}
