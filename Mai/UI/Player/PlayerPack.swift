import Foundation
import Metal
import simd

/// A disc's own file: a JSON header, then vertices, indices and textures laid
/// out as the GPU reads them, so opening one is little more than a copy.
/// assets/player/pack.py writes these and describes the layout.
struct PlayerPack: Sendable {
    struct Header: Decodable, Sendable {
        struct Mesh: Decodable, Sendable {
            let node, material: String
            let vertices, indices: [Int]
            let wide: Bool
            let low, span: SIMD3<Float>
            let uvLow, uvSpan: SIMD2<Float>
        }
        struct Texture: Decodable, Sendable {
            let name, format: String
            let width, height: Int
            let levels: [[Int]]
        }

        let id: String
        let info: Info
        let meshes: [Mesh]
        let textures: [Texture]
    }

    /// A material: which shader draws it, and its colour with roughness.
    struct Finish: Decodable, Sendable { let shader: String; let color: SIMD4<Float> }

    struct Info: Decodable, Sendable {
        let finishes: [String: Finish]
        /// In the sand garden: where each one is, how big, and how it's turned.
        let stones: [SIMD4<Float>]?
    }

    enum Failure: Error { case missing(String), damaged(String) }

    let header: Header
    private let data: Data
    private let start: Int

    init(_ item: PlayerItem, in bundle: Bundle = .main) throws {
        guard let url = bundle.url(forResource: item.id, withExtension: "disc") else { throw Failure.missing(item.id) }
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard data.count > 8, data.prefix(4) == Data("MAI1".utf8) else { throw Failure.damaged(item.id) }
        let length = Int(data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self) })
        guard data.count >= 8 + length else { throw Failure.damaged(item.id) }
        header = try JSONDecoder().decode(Header.self, from: data[8..<(8 + length)])
        start = (8 + length + 255) / 256 * 256
        self.data = data
    }

    /// Everything the GPU needs, on whichever thread asked.
    func upload(to device: any MTLDevice) throws -> PlayerModel {
        try data.withUnsafeBytes { raw in
            let blobs = raw.baseAddress!.advanced(by: start)
            let meshes = try header.meshes.map { mesh in
                let width = mesh.wide ? 4 : 2
                guard let vertices = device.makeBuffer(bytes: blobs + mesh.vertices[0], length: mesh.vertices[1] * 16),
                      let indices = device.makeBuffer(bytes: blobs + mesh.indices[0], length: mesh.indices[1] * width) else {
                    throw Failure.damaged(header.id)
                }
                return PlayerModel.Mesh(node: mesh.node, material: mesh.material, vertices: vertices, indices: indices,
                                        count: mesh.indices[1], type: mesh.wide ? .uint32 : .uint16,
                                        low: SIMD4(mesh.low, 0), span: SIMD4(mesh.span, 0), uv: SIMD4(lowHalf: mesh.uvLow, highHalf: mesh.uvSpan))
            }
            var textures: [String: any MTLTexture] = [:]
            for texture in header.textures {
                let format: MTLPixelFormat = switch texture.format {
                case "astc4x4": .astc_4x4_ldr
                case "astc4x4s": .astc_4x4_srgb
                case "astc5x5": .astc_5x5_ldr
                case "astc5x5s": .astc_5x5_srgb
                default: throw Failure.damaged(texture.format)
                }
                let spec = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: texture.width, height: texture.height, mipmapped: texture.levels.count > 1)
                spec.mipmapLevelCount = texture.levels.count
                spec.usage = .shaderRead
                spec.storageMode = .shared
                guard let made = device.makeTexture(descriptor: spec) else { throw Failure.damaged(texture.name) }
                for (level, entry) in texture.levels.enumerated() {
                    made.replace(region: MTLRegionMake2D(0, 0, max(1, texture.width >> level), max(1, texture.height >> level)),
                                 mipmapLevel: level, withBytes: blobs + entry[0], bytesPerRow: entry[1])
                }
                made.label = texture.name
                textures[texture.name] = made
            }
            return PlayerModel(id: header.id, info: header.info, meshes: meshes, textures: textures)
        }
    }
}

/// A disc as the GPU holds it. Nothing here changes once made.
final class PlayerModel: @unchecked Sendable {
    struct Mesh {
        let node, material: String
        let vertices, indices: any MTLBuffer
        let count: Int
        let type: MTLIndexType
        let low, span, uv: SIMD4<Float>
    }

    let id: String
    let info: PlayerPack.Info
    let meshes: [Mesh]
    let textures: [String: any MTLTexture]

    init(id: String, info: PlayerPack.Info, meshes: [Mesh], textures: [String: any MTLTexture]) {
        (self.id, self.info, self.meshes, self.textures) = (id, info, meshes, textures)
    }
}
