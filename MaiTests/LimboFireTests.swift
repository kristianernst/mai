import Metal
import UIKit
import XCTest
@testable import Mai

/// The fire of the limbo is larger than Juju's square. It gets all the room it needs, and Juju doesn't move for it.
@MainActor
final class LimboFireTests: XCTestCase {
    private nonisolated static let side = 300

    /// Whatever reaches the end of the picture fades there, and a flame that does has a flat top.
    func testNoFlameReachesTheEndOfThePicture() throws {
        for character in CompanionLook.Character.allCases {
            let stage = try Stage(), burning = limbo(character).filter { $0.scene.barFrom.w + $0.scene.wick.w + $0.scene.bend.w > 0 }
            XCTAssertGreaterThan(burning.count, 150)
            var worst = (lit: 0, time: 0.0)
            for (time, scene) in burning {
                let around = Int((Float(Self.side) * (scene.room - 1) / 2).rounded()), wide = Self.side + 2 * around
                let picture = try stage.draw(scene, around: around), rim = wide / 25
                var lit = 0
                for y in 0..<wide {
                    for x in 0..<wide where min(x, y, wide - 1 - x, wide - 1 - y) < rim && picture[(y * wide + x) * 4 + 3] > 12 { lit += 1 }
                }
                if lit > worst.lit { worst = (lit, time) }
            }
            // A few sparks may fly further.
            XCTAssertLessThan(worst.lit, 60, "\(character): fire at the end of the picture after \(worst.time) seconds. Make CompanionScene.room larger.")
        }
    }

    /// The sheet the flames are painted on has an end, too. Where it cuts them, many stop in the very same row.
    func testFlamesEndInTipsHoweverHighTheyBurn() throws {
        let stage = try Stage(), around = 90, wide = Self.side + 2 * around
        // The fire looks different at any moment. At these two it burns very high.
        for clock in [36.9, 136.8] {
            var worst = (tops: 0, time: 0.0)
            for (time, scene) in limbo(.stereo, at: clock) where scene.fire.x > 1.02 {
                var alone = scene
                for part in [\CompanionScene.transform, \.left, \.middle, \.right] { alone[keyPath: part].columns.3.y = -40 }
                let picture = try stage.draw(alone, around: around)
                var tops = [Int](repeating: 0, count: wide)
                for x in 0..<wide { if let y = (0..<wide).first(where: { picture[($0 * wide + x) * 4 + 3] > 90 }) { tops[y] += 1 } }
                // The pole is straight and may be. The flames are above it.
                let first = tops.firstIndex { $0 > 0 }!, pole = tops.lastIndex { $0 > 0 }!, most = tops[..<((first + pole) / 2)].max() ?? 0
                if most > worst.tops { worst = (most, time) }
            }
            XCTAssertGreaterThan(worst.tops, 0)
            XCTAssertLessThan(worst.tops, 38, "Flames cut off \(worst.time) seconds into the limbo. See ceiling() in Limbo.metal.")
        }
    }

    func testJujuStaysOnItsPixelsWhenThePictureGrows() throws {
        for character in CompanionLook.Character.allCases {
            let stage = try Stage(), side = Self.side
            for (time, scene) in limbo(character) where Int(time * 10) % 5 == 0 {
                // Without the fire, which may look different where it was cut off.
                var calm = scene
                (calm.barFrom.w, calm.wick.w, calm.bend.w) = (0, 0, 0)
                let small = try stage.draw(calm, around: 0), large = try stage.draw(calm, around: 90), wide = side + 180
                var moved = 0
                for y in 0..<side {
                    for x in 0..<(side * 4) where abs(Int(small[y * side * 4 + x]) - Int(large[((y + 90) * wide + 90) * 4 + x])) > 24 { moved += 1 }
                }
                XCTAssertEqual(moved, 0, "\(character) after \(time) seconds")
            }
        }
    }

    /// A larger picture that's squeezed into the view makes Juju small, and one that stays costs battery.
    func testOnlyThePictureGrowsAndOnlyWhileItBurns() async throws {
        _ = await CompanionBody.renderer
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 320)), view = CompanionSurface()
        view.frame = CGRect(x: 60, y: 60, width: 200, height: 200)
        window.addSubview(view)
        window.isHidden = false
        view.layoutIfNeeded()
        let picture = try XCTUnwrap(view.subviews.first), layer = try XCTUnwrap(picture.layer as? CAMetalLayer), own = 200 * layer.contentsScale
        view.show(CompanionFrame(), look: .init(character: .stereo), still: false)
        for _ in 0..<100 where view.alpha == 0 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(view.alpha, 1)
        var most: CGFloat = 0
        for (time, frame) in Self.frames() {
            view.show(frame, look: .init(character: .stereo), still: false)
            most = max(most, picture.frame.width)
            // It shrinks and grows together with the view, not at the next layout. Otherwise it jumps when the keyboard comes.
            let part = picture.frame.width / 200
            view.frame.size = CGSize(width: 100, height: 100)
            XCTAssertEqual(picture.frame.width, 100 * part, accuracy: 0.1, "after \(time) seconds")
            XCTAssertEqual(picture.center.x, 50, accuracy: 0.1, "after \(time) seconds")
            view.frame.size = CGSize(width: 200, height: 200)
            XCTAssertEqual(picture.center.y, 100, accuracy: 0.1, "after \(time) seconds")
            // Two pictures may be on their way. Then the next one waits.
            try await Task.sleep(for: .milliseconds(4))
        }
        XCTAssertEqual(most, 320, accuracy: 0.1)
        XCTAssertEqual(picture.frame.width, 200, accuracy: 0.1)
        XCTAssertEqual(layer.drawableSize.width, own)
        XCTAssertEqual(view.frame, CGRect(x: 60, y: 60, width: 200, height: 200))
    }

    // MARK: - Drawing

    /// The limbo as it is on the main stage, with a second before it and one after it.
    private static func frames(at clock: Double = 0) -> [(time: Double, frame: CompanionFrame)] {
        let step = CompanionStep.limbo
        return stride(from: -1, to: step.seconds + 1, by: 1.0 / 30).map { time in
            var frame = CompanionFrame()
            (frame.time, frame.trick, frame.trickStep) = (clock + time + 1, time < 0 ? 1 : Float(min(1, time / step.seconds)), step)
            return (time, frame)
        }
    }

    private func limbo(_ character: CompanionLook.Character, at clock: Double = 0) -> [(time: Double, scene: CompanionScene)] {
        var rig = CompanionRig()
        return Self.frames(at: clock).map { ($0.time, rig.step($0.frame, look: CompanionLook(character: character))) }
    }

    private struct Stage {
        let renderer: CompanionRenderer

        init() throws {
            let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
            renderer = try CompanionRenderer(device: device, library: XCTUnwrap(device.makeDefaultLibrary()),
                                             stereoURL: XCTUnwrap(Bundle.main.url(forResource: "stereo", withExtension: "pack")),
                                             chirpURL: XCTUnwrap(Bundle.main.url(forResource: "chirp", withExtension: "pack")))
        }

        /// Blue, green, red and alpha, row by row from the top.
        func draw(_ scene: CompanionScene, around: Int) throws -> [UInt8] {
            let wide = LimboFireTests.side + 2 * around
            func texture(_ format: MTLPixelFormat, samples: Int = 1) throws -> any MTLTexture {
                let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: wide, height: wide, mipmapped: false)
                (d.usage, d.storageMode) = (.renderTarget, samples > 1 ? .private : .shared)
                if samples > 1 { (d.textureType, d.sampleCount) = (.type2DMultisample, samples) }
                return try XCTUnwrap(renderer.device.makeTexture(descriptor: d))
            }
            let pass = MTLRenderPassDescriptor(), target = try texture(CompanionRenderer.format)
            pass.colorAttachments[0].texture = try texture(CompanionRenderer.format, samples: CompanionRenderer.samples)
            pass.colorAttachments[0].resolveTexture = target
            (pass.colorAttachments[0].loadAction, pass.colorAttachments[0].storeAction) = (.clear, .multisampleResolve)
            pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
            pass.depthAttachment.texture = try texture(.depth32Float, samples: CompanionRenderer.samples)
            (pass.depthAttachment.loadAction, pass.depthAttachment.clearDepth) = (.clear, 1)
            let commands = try XCTUnwrap(renderer.queue.makeCommandBuffer())
            renderer.encode(scene, pixels: Float(LimboFireTests.side), around: Float(around), into: pass, commands: commands)
            commands.commit()
            commands.waitUntilCompleted()
            var picture = [UInt8](repeating: 0, count: wide * wide * 4)
            target.getBytes(&picture, bytesPerRow: wide * 4, from: MTLRegionMake2D(0, 0, wide, wide), mipmapLevel: 0)
            return picture
        }
    }
}
