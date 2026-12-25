import CoreVideo
import Metal
import simd

/// Makes a calm outline out of Vision's rough mask, on the graphics chip. One picture after the other,
/// always from the same queue. It remembers one outline and the joints that belong to it, nothing else.
final class Cutter: @unchecked Sendable {
    enum Failure: Error { case noMetal }

    /// What's known about one picture. Without a mask, the last outline moves along with the joints.
    struct Job {
        var picture: CVPixelBuffer, mask: CVPixelBuffer?, islands: Islands?, bodies: [BodyPose]
        /// Somebody is there, 0 to 1, and how bright the room is.
        var presence: Float = 1, light: Float = 0.5
    }

    private let queue: any MTLCommandQueue, carry: any MTLComputePipelineState, refine: any MTLComputePipelineState, remember: any MTLComputePipelineState
    private let cache: CVMetalTextureCache, nothing: any MTLTexture
    private var pool: CVPixelBufferPool?, size = SIMD2<Int>.zero
    /// The last outline, the same one moved along, and room for the next.
    private var memory: (any MTLTexture)?, carried: (any MTLTexture)?, spare: (any MTLTexture)?, last: [BodyPose]?
    private var islands: [any MTLTexture] = [], turn = 0
    /// The empty room as far as it has been seen, a few hundred pixels across.
    private var room: (any MTLTexture)?, nextRoom: (any MTLTexture)?, isRoomKnown = false
    /// Views of buffers that the chip is about to read.
    private var held: PictureViews?
    /// Lines in the outline. Sharp on a phone's screen, and less than half of the camera's picture.
    static let height = 960

    /// Mirrors Bone and Setup in Cutout.metal.
    private struct Bone { var oldA = SIMD2<Float>.zero, oldB = SIMD2<Float>.zero, newA = SIMD2<Float>.zero, newB = SIMD2<Float>.zero, reach: Float = 1, sure: Float = 0, trunk: Float = 0, loose: Float = 1 }
    private struct Setup { var aspect: Float, grain: Float, hold: Float, presence: Float, bones: UInt32, fresh: UInt32, isColour: UInt32, free: UInt32 = 0 }

    init(device: any MTLDevice, library: any MTLLibrary) throws {
        var cache: CVMetalTextureCache?
        CVMetalTextureCacheCreate(nil, nil, device, nil, &cache)
        guard let queue = device.makeCommandQueue(), let cache, let first = library.makeFunction(name: "cutout::carry"), let second = library.makeFunction(name: "cutout::refine"), let third = library.makeFunction(name: "cutout::remember") else { throw Failure.noMetal }
        (self.queue, self.cache) = (queue, cache)
        (carry, refine, remember) = (try device.makeComputePipelineState(function: first), try device.makeComputePipelineState(function: second), try device.makeComputePipelineState(function: third))
        let small = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: Islands.width, height: Islands.height, mipmapped: false)
        // A room nobody has seen yet.
        let blank = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
        guard let nothing = device.makeTexture(descriptor: blank) else { throw Failure.noMetal }
        nothing.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: [0, 128, 128, 0] as [UInt8], bytesPerRow: 4)
        self.nothing = nothing
        islands = (0..<4).compactMap { _ in device.makeTexture(descriptor: small) }
        guard islands.count == 4 else { throw Failure.noMetal }
    }

    /// Hands over the finished outline as soon as the graphics chip is done, in order, on a thread of its own.
    /// Nil when there's nothing to go by yet.
    func cut(_ job: Job, done: @escaping @Sendable (_ matte: CVPixelBuffer?, _ seconds: Double) -> Void) {
        CVMetalTextureCacheFlush(cache, 0)
        prepare(for: job.picture)
        held = PictureViews(cache)
        defer { held = nil }
        let rough = job.mask.flatMap { texture($0, .r8Unorm) }
        guard rough != nil || last != nil, let matte = makeMatte(), let out = texture(matte, .r8Unorm, writes: true), let memory, let carried, let spare, let room, let nextRoom,
              let (bright, tint) = planes(of: job.picture), let commands = queue.makeCommandBuffer(), let encoder = commands.makeComputeCommandEncoder() else { return done(nil, 0) }
        let bones = bones(to: job.bodies), kept = islands[turn]
        if let found = job.islands {
            turn = (turn + 1) % islands.count
            kept.replace(region: MTLRegionMake2D(0, 0, Islands.width, Islands.height), mipmapLevel: 0, withBytes: found.keep, bytesPerRow: Islands.width)
        }
        var setup = Setup(aspect: aspect, grain: 0.045 + 0.05 * max(0, 0.35 - job.light), hold: last == nil ? 0 : 0.7, presence: job.presence,
                          bones: UInt32(bones.count), fresh: rough == nil ? 0 : 1, isColour: CVPixelBufferIsPlanar(job.picture) ? 0 : 1)
        func run(_ pipeline: any MTLComputePipelineState, _ textures: [(any MTLTexture)?], _ size: SIMD2<Int>) {
            encoder.setComputePipelineState(pipeline)
            for (i, t) in textures.enumerated() { encoder.setTexture(t, index: i) }
            encoder.setBytes(&setup, length: MemoryLayout<Setup>.stride, index: 0)
            encoder.setBytes(bones.isEmpty ? [Bone()] : bones, length: MemoryLayout<Bone>.stride * max(1, bones.count), index: 1)
            encoder.dispatchThreads(MTLSize(width: size.x, height: size.y, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
        }
        if last != nil { run(carry, [memory, carried], size) }
        run(refine, [bright, tint, rough ?? carried, last == nil ? rough : carried, out, spare, kept, isRoomKnown ? room : nothing], size)
        // Only from pictures that Vision has looked at, or a moving edge would leave its colour in the room.
        if let rough { run(remember, [bright, tint, rough, spare, isRoomKnown ? room : nothing, nextRoom], SIMD2(nextRoom.width, nextRoom.height)) }
        encoder.endEncoding()
        // Everything the chip still reads has to stay until it's done.
        nonisolated(unsafe) let (used, finished) = (job, matte)
        let views = held
        commands.addCompletedHandler { commands in
            withExtendedLifetime((used, views)) { done(commands.status == .completed ? finished : nil, commands.gpuEndTime - commands.gpuStartTime) }
        }
        commands.commit()
        (self.memory, self.spare, last) = (spare, memory, job.bodies)
        if rough != nil { (self.room, self.nextRoom, isRoomKnown) = (nextRoom, room, true) }
    }

    /// Lets go of the last outline and of the empty room. What the chip still reads goes when it's done.
    func forget() {
        (last, isRoomKnown, size) = (nil, false, .zero)
        (memory, carried, spare, room, nextRoom, pool) = (nil, nil, nil, nil, nil, nil)
        CVMetalTextureCacheFlush(cache, 0)
    }
    var isEmpty: Bool { memory == nil && carried == nil && spare == nil && room == nil && nextRoom == nil && pool == nil }

    // MARK: - Joints

    /// How wide each is, in torsos, and how much further its clothes can reach. The second is the spine.
    private static let limbs: [(BodyPose.Joint, BodyPose.Joint, reach: Float, loose: Float)] = [
        (.neck, .head, 0.24, 2), (.neck, .root, 0.30, 2), (.leftShoulder, .leftHip, 0.20, 2), (.rightShoulder, .rightHip, 0.20, 2),
        (.leftShoulder, .leftElbow, 0.13, 1.1), (.leftElbow, .leftWrist, 0.115, 1), (.rightShoulder, .rightElbow, 0.13, 1.1), (.rightElbow, .rightWrist, 0.115, 1),
        (.leftHip, .leftKnee, 0.17, 2.4), (.leftKnee, .leftAnkle, 0.13, 2), (.rightHip, .rightKnee, 0.17, 2.4), (.rightKnee, .rightAnkle, 0.13, 2)
    ]

    /// Every limb that both pictures know, in the picture's own unmirrored space, and the hands, which Vision has no joint for.
    private func bones(to bodies: [BodyPose]) -> [Bone] {
        bodies.prefix(3).flatMap { body -> [Bone] in
            let aspect = aspect, place = body.point(.root)
            guard let torso = body.torso, let before = last?.min(by: { simd_distance($0.point(.root), place) < simd_distance($1.point(.root), place) }) ?? (last == nil ? body : nil) else { return [] }
            func spot(_ b: BodyPose, _ j: BodyPose.Joint) -> SIMD2<Float> { SIMD2(aspect - b[j].x, 1 - b[j].y) }
            return Self.limbs.enumerated().flatMap { i, limb -> [Bone] in
                let (a, b, reach, loose) = limb
                guard body.sees(a, b), before.sees(a, b) else { return [] }
                let bone = Bone(oldA: spot(before, a), oldB: spot(before, b), newA: spot(body, a), newB: spot(body, b), reach: reach * torso,
                                sure: min(1, min(body[a].z, body[b].z) * 1.6), trunk: i == 1 ? 1 : 0, loose: loose)
                guard b == .leftWrist || b == .rightWrist else { return [bone] }
                var hand = bone
                (hand.oldA, hand.oldB) = (bone.oldB, bone.oldB + (bone.oldB - bone.oldA) * 0.55)
                (hand.newA, hand.newB) = (bone.newB, bone.newB + (bone.newB - bone.newA) * 0.55)
                return [bone, hand]
            }
        }
    }

    // MARK: - Buffers

    private var aspect: Float { Float(size.x) / Float(max(1, size.y)) }

    private func prepare(for picture: CVPixelBuffer) {
        let w = CVPixelBufferGetWidth(picture), h = CVPixelBufferGetHeight(picture), tall = min(Self.height, h)
        let size = SIMD2((w * tall / h + 1) / 2 * 2, tall)
        guard size != self.size else { return }
        // A phone that was turned around has another picture, and the old outline doesn't fit it.
        (self.size, last, isRoomKnown) = (size, nil, false)
        let kind = [kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_OneComponent8, kCVPixelBufferWidthKey: size.x, kCVPixelBufferHeightKey: size.y,
                    kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary, kCVPixelBufferMetalCompatibilityKey: true] as CFDictionary
        pool = nil
        CVPixelBufferPoolCreate(nil, [kCVPixelBufferPoolMinimumBufferCountKey: 5] as CFDictionary, kind, &pool)
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rg8Unorm, width: size.x, height: size.y, mipmapped: false)
        (d.usage, d.storageMode) = ([.shaderRead, .shaderWrite], .private)
        let small = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: size.x * 3 / 8, height: size.y * 3 / 8, mipmapped: false)
        (small.usage, small.storageMode) = (d.usage, d.storageMode)
        (room, nextRoom) = (queue.device.makeTexture(descriptor: small), queue.device.makeTexture(descriptor: small))
        (memory, carried, spare) = (queue.device.makeTexture(descriptor: d), queue.device.makeTexture(descriptor: d), queue.device.makeTexture(descriptor: d))
    }

    private func makeMatte() -> CVPixelBuffer? {
        var matte: CVPixelBuffer?
        if let pool { CVPixelBufferPoolCreatePixelBuffer(nil, pool, &matte) }
        return matte
    }

    private func planes(of picture: CVPixelBuffer) -> (any MTLTexture, any MTLTexture)? {
        guard CVPixelBufferIsPlanar(picture) else { return texture(picture, .bgra8Unorm).map { ($0, $0) } }
        guard let bright = texture(picture, .r8Unorm), let tint = texture(picture, .rg8Unorm, plane: 1) else { return nil }
        return (bright, tint)
    }

    private func texture(_ buffer: CVPixelBuffer, _ format: MTLPixelFormat, plane: Int = 0, writes: Bool = false) -> (any MTLTexture)? {
        var made: CVMetalTexture?
        let isPlanar = CVPixelBufferIsPlanar(buffer)
        let usage: CFDictionary? = writes ? [kCVMetalTextureUsage: MTLTextureUsage([.shaderRead, .shaderWrite]).rawValue] as CFDictionary : nil
        CVMetalTextureCacheCreateTextureFromImage(nil, cache, buffer, usage, format,
                                                  isPlanar ? CVPixelBufferGetWidthOfPlane(buffer, plane) : CVPixelBufferGetWidth(buffer),
                                                  isPlanar ? CVPixelBufferGetHeightOfPlane(buffer, plane) : CVPixelBufferGetHeight(buffer), plane, &made)
        if let made { held?.keep(made) }
        return made.flatMap(CVMetalTextureGetTexture)
    }
}
