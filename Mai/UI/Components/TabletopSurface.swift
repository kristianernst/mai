import MetalKit
import SwiftUI

/// The stage and its reflection share one render. Render at most two pixels
/// per point, including on the higher-density inner screen.
struct TabletopSurface: UIViewRepresentable {
    let orchestrator: MaiOrchestrator
    let visual: TabletopVisual
    let horizon: Float
    let tilt: SIMD2<Float>
    let visible: Bool
    let moving: Bool
    static var isAvailable: Bool { Renderer.pipelines != nil }

    func makeCoordinator() -> Renderer { Renderer() }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: Renderer.pipelines?.device)
        view.preferredFramesPerSecond = 30
        view.isUserInteractionEnabled = false
        view.delegate = context.coordinator
        view.clearColor = MTLClearColorMake(0.01, 0.02, 0.04, 1)
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {
        let renderer = context.coordinator
        renderer.scene = self
        view.contentScaleFactor = min(2, view.traitCollection.displayScale)
        view.isPaused = !moving
        view.enableSetNeedsDisplay = !moving
        if !moving {
            renderer.lastFrame = nil
            if visible { view.setNeedsDisplay() }
        }
    }

    static func dismantleUIView(_ view: MTKView, coordinator: Renderer) {
        view.isPaused = true
        view.delegate = nil
        coordinator.scene = nil
    }

    @MainActor
    final class Renderer: NSObject, MTKViewDelegate {
        static let pipelines = try? Pipelines()
        var scene: TabletopSurface?
        var lastFrame: CFTimeInterval?
        private var texture: MTLTexture?
        private var time: Float = 0
        private var levels = SIMD3<Float>.zero
        private var pose: SIMD4<Float>?

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
            texture = nil
        }

        func draw(in view: MTKView) {
            guard let scene, scene.visible, let gpu = Self.pipelines,
                  let drawable = view.currentDrawable, let display = view.currentRenderPassDescriptor,
                  let commands = gpu.queue.makeCommandBuffer() else { return }
            let width = drawable.texture.width
            let height = max(1, Int(Float(drawable.texture.height) * scene.horizon))
            if texture?.width != width || texture?.height != height {
                let spec = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float,
                                                                    width: width, height: height, mipmapped: true)
                spec.usage = [.renderTarget, .shaderRead]
                spec.storageMode = .private
                texture = gpu.device.makeTexture(descriptor: spec)
            }
            guard let texture else { return }

            let now = CACurrentMediaTime()
            let dt = Float(min(0.1, now - (lastFrame ?? now)))
            lastFrame = scene.moving ? now : nil
            let player = scene.orchestrator
            let palette = player.vibe
            let target = SIMD4(scene.tilt.x, scene.tilt.y, scene.visual.weights.x, scene.visual.weights.y)
            var camera = pose ?? target
            if scene.moving {
                camera += (target - camera) * (1 - exp(-10 * dt))
                let sound = player.audioDirector.visualizerLevels ?? .zero
                for i in 0..<3 {
                    // A fast attack keeps transients sharp. Ease back between notes.
                    let speed: Float = sound[i] > levels[i] ? 24 : 6
                    levels[i] += (sound[i] - levels[i]) * (1 - exp(-speed * dt))
                }
                let rate: Float = player.state == .idle ? 0.35 : 0.62 + Float(palette.energy) * 0.45
                time += dt * (rate + 0.45 * levels.y)
            } else {
                camera = target
            }
            pose = camera

            // Matches StageFrame in Tabletop.metal.
            var frame = (
                SIMD4(Float(width), Float(height), scene.horizon, time),
                SIMD4(levels, Float(palette.primaryHue)),
                camera
            )
            let bytes = MemoryLayout.size(ofValue: frame)
            let offscreen = MTLRenderPassDescriptor()
            offscreen.colorAttachments[0].texture = texture
            offscreen.colorAttachments[0].loadAction = .dontCare
            offscreen.colorAttachments[0].storeAction = .store
            guard let stage = commands.makeRenderCommandEncoder(descriptor: offscreen) else { return }
            stage.setVertexBytes(&frame, length: bytes, index: 0)
            stage.setFragmentBytes(&frame, length: bytes, index: 0)
            stage.setRenderPipelineState(gpu.sky)
            stage.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            stage.setRenderPipelineState(gpu.silk)
            stage.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 2 * (384 + 1), instanceCount: 96)
            stage.setRenderPipelineState(gpu.dust)
            stage.drawPrimitives(type: .point, vertexStart: 0, vertexCount: 2600)
            stage.endEncoding()

            guard let blit = commands.makeBlitCommandEncoder() else { return }
            blit.generateMipmaps(for: texture)
            blit.endEncoding()
            guard let floor = commands.makeRenderCommandEncoder(descriptor: display) else { return }
            floor.setRenderPipelineState(gpu.reflect)
            floor.setFragmentBytes(&frame, length: bytes, index: 0)
            floor.setFragmentTexture(texture, index: 0)
            floor.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            floor.endEncoding()
            commands.present(drawable)
            commands.commit()
        }
    }

    struct Pipelines {
        let device: MTLDevice
        let queue: MTLCommandQueue
        let sky, silk, dust, reflect: MTLRenderPipelineState

        init?() throws {
            guard let device = MTLCreateSystemDefaultDevice(), let library = device.makeDefaultLibrary(),
                  let queue = device.makeCommandQueue() else { return nil }
            self.device = device
            self.queue = queue
            func pipeline(_ vertex: String, _ fragment: String, additive: Bool = false,
                          format: MTLPixelFormat = .rgba16Float) throws -> MTLRenderPipelineState {
                let spec = MTLRenderPipelineDescriptor()
                spec.vertexFunction = library.makeFunction(name: vertex)
                spec.fragmentFunction = library.makeFunction(name: fragment)
                let output = spec.colorAttachments[0]!
                output.pixelFormat = format
                output.isBlendingEnabled = additive
                output.destinationRGBBlendFactor = .one
                return try device.makeRenderPipelineState(descriptor: spec)
            }
            sky = try pipeline("stageQuad", "stageSky")
            silk = try pipeline("stageThread", "stageFiber", additive: true)
            dust = try pipeline("stageParticle", "stageSpark", additive: true)
            reflect = try pipeline("stageQuad", "stageReflection", format: .bgra8Unorm)
        }
    }
}
