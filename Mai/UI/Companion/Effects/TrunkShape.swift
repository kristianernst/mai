import Metal
import simd

/// Where the tip of the trunk is for every reach, measured once from the shader that bends it.
struct TrunkShape: Sendable {
    /// The spot on the face that becomes the tip, and how far it moves sideways and forwards.
    private var root = SIMD3<Float>.zero, travel = [SIMD2<Float>]()
    private static let steps = 14, longest: Float = 1.4

    static let none = TrunkShape()
    private init() {}

    /// `points` are the vertices of the face, before anything has moved.
    init?(points: [SIMD4<Float>], device: any MTLDevice, queue: any MTLCommandQueue, library: any MTLLibrary) {
        guard !points.isEmpty, let function = library.makeFunction(name: "stereo::trunkProbe"),
              let pipeline = try? device.makeComputePipelineState(function: function),
              let face = device.makeBuffer(bytes: points, length: points.count * 16, options: .storageModeShared) else { return nil }
        /// Everything's displacement for one reach and one direction.
        func bend(_ poses: [(reach: Float, axis: SIMD2<Float>)], _ points: any MTLBuffer, _ count: Int) -> [[SIMD4<Float>]]? {
            guard let commands = queue.makeCommandBuffer(), let e = commands.makeComputeCommandEncoder() else { return nil }
            let results = poses.map { _ in device.makeBuffer(length: count * 16, options: .storageModeShared) }
            e.setComputePipelineState(pipeline)
            e.setBuffer(points, offset: 0, index: 0)
            for (pose, result) in zip(poses, results) {
                var scene = CompanionScene()
                scene.trunk = SIMD4(pose.axis.x, pose.axis.y, pose.reach, 0)
                scene.move.y = min(1, pose.reach)
                e.setBytes(&scene, length: MemoryLayout<CompanionScene>.stride, index: 1)
                e.setBuffer(result, offset: 0, index: 2)
                e.dispatchThreads(MTLSize(width: count, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: min(count, pipeline.maxTotalThreadsPerThreadgroup), height: 1, depth: 1))
            }
            e.endEncoding()
            commands.commit()
            commands.waitUntilCompleted()
            guard commands.status == .completed else { return nil }
            return results.compactMap { buffer in
                buffer.map { Array(UnsafeBufferPointer(start: $0.contents().bindMemory(to: SIMD4<Float>.self, capacity: count), count: count)) }
            }
        }
        // The tip is what travels furthest.
        guard let far = bend([(1, .zero)], face, points.count)?.first,
              let tip = far.indices.max(by: { simd_length_squared(far[$0]) < simd_length_squared(far[$1]) }), simd_length(far[tip]) > 0.02,
              let one = device.makeBuffer(bytes: [points[tip]], length: 16, options: .storageModeShared) else { return nil }
        let reaches = (0...Self.steps).map { Float($0) / Float(Self.steps) * Self.longest }
        guard let straight = bend(reaches.map { ($0, .zero) }, one, 1), let up = bend(reaches.map { ($0, SIMD2(0, 1)) }, one, 1) else { return nil }
        let start = points[tip]
        root = SIMD3(start.x, start.y, start.z)
        travel = zip(straight, up).map { SIMD2($1[0].y - $0[0].y, $0[0].z) }
    }

    /// In the dancer's space.
    func tip(of s: CompanionScene) -> SIMD3<Float>? {
        guard !travel.isEmpty else { return nil }
        let x = min(Float(Self.steps), max(0, s.trunk.z / Self.longest * Float(Self.steps))), i = min(Self.steps - 1, Int(x)), k = x - Float(i)
        let go = travel[i] * (1 - k) + travel[i + 1] * k
        let size = SIMD3(1 + 0.34 * s.body.x, 1 - s.body.x, 1 + 0.34 * s.body.x)
        let q = s.transform * SIMD4(root * size - SIMD3(0, 0.52, 0) + SIMD3(s.trunk.x * go.x, s.trunk.y * go.x, go.y), 1)
        return SIMD3(q.x, q.y, q.z)
    }
}
