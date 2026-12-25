// Offline check for the rendered two and three dancer routines (30 fps, one dancer per lane).
// swiftc -O -swift-version 6 Mai/Services/Motion/{BodyPose,PoseEstimator}.swift research/dance/bench/group.swift -o /tmp/group
// /tmp/group /tmp/mai-dance-bench/three 3 /tmp/three.json [scale]
// A scale below 1 shrinks the entire room in the same frame to exercise distant bodies.
import CoreVideo
import Foundation
import ImageIO

@main
struct GroupBench {
    struct Frame: Encodable {
        let i: Int, aspect: Float, bodies: [[[Float]]]
    }

    static func main() async throws {
        let args = CommandLine.arguments
        guard (4...5).contains(args.count), let count = Int(args[2]), (2...4).contains(count),
              let scale = Double(args.count == 5 ? args[4] : "1"), scale > 0, scale <= 1 else {
            fatalError("Usage: group <folder of numbered jpgs> <people> <output.json> [scale from 0 to 1]")
        }
        let folder = URL(fileURLWithPath: args[1])
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "jpg" }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        guard !files.isEmpty else { throw CocoaError(.fileNoSuchFile) }
        let estimator = PoseEstimator()
        var frames = [Frame](), complete = 0, seen = [Int](repeating: 0, count: count), histogram = [Int: Int]()
        var lastOrder: [Int]?, swaps = 0, gap = 0, longestGap = 0
        for file in files {
            let buffer = try picture(file, scale: scale)
            let aspect = Float(CVPixelBufferGetWidth(buffer)) / Float(CVPixelBufferGetHeight(buffer))
            let poses = try await estimator.bodies(in: buffer)
            guard let index = Int(file.deletingPathExtension().lastPathComponent) else { throw CocoaError(.fileReadInvalidFileName) }
            frames.append(Frame(i: index, aspect: aspect, bodies: poses.map { pose in
                BodyPose.Joint.allCases.map { let p = pose[$0]; return [p.x, p.y, p.z] }
            }))
            histogram[poses.count, default: 0] += 1
            // A duplicate in the same lane can't make up for a missing neighbour.
            var order = [Int]()
            for pose in poses where (pose.torso ?? 0) > 0.04 {
                let x = (pose.point(.root).x / aspect - 0.5) / Float(scale) + 0.5
                if x >= 0, x < 1 { order.append(Int(x * Float(count))) }
            }
            let lanes = Set(order)
            for lane in lanes { seen[lane] += 1 }
            if lanes.count == count {
                if let lastOrder, lastOrder != order { swaps += 1 }
                lastOrder = order
                complete += 1
                gap = 0
            } else if complete > 0 {
                gap += 1
                longestGap = max(gap, longestGap)
                lastOrder = nil
            }
        }
        try JSONEncoder().encode(frames).write(to: URL(fileURLWithPath: args[3]), options: .withoutOverwriting)
        print("\(folder.lastPathComponent) scale \(scale), \(frames.count) frames. Raw detections (count: frames) \(histogram)")
        print("Frames with a usable torso per lane \(seen), all lanes \(complete)/\(frames.count)")
        print("Longest gap after first full group: \(longestGap) frames. Order changes between consecutive full frames: \(swaps)")
    }

    static func picture(_ file: URL, scale: Double) throws -> CVPixelBuffer {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { throw CocoaError(.fileReadCorruptFile) }
        var pixelBuffer: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary
        guard CVPixelBufferCreate(nil, image.width, image.height, kCVPixelFormatType_32BGRA, attributes, &pixelBuffer) == kCVReturnSuccess,
              let buffer = pixelBuffer, CVPixelBufferLockBaseAddress(buffer, []) == kCVReturnSuccess else { throw CocoaError(.coderInvalidValue) }
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let canvas = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: image.width, height: image.height, bitsPerComponent: 8,
                                     bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                     bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { throw CocoaError(.coderInvalidValue) }
        let room = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        canvas.setFillColor(gray: 0.5, alpha: 1)
        canvas.fill(room)
        canvas.draw(image, in: room.insetBy(dx: room.midX * (1 - scale), dy: room.midY * (1 - scale)))
        return buffer
    }
}
