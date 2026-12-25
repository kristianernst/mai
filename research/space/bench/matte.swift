// Cuts the dancer out of every picture, the way the phone does: Vision's person segmentation. matte <folder of jpg> <folder for png>
import CoreImage
import Foundation
import Vision
let from = URL(fileURLWithPath: CommandLine.arguments[1]), to = URL(fileURLWithPath: CommandLine.arguments[2])
try FileManager.default.createDirectory(at: to, withIntermediateDirectories: true)
let names = try FileManager.default.contentsOfDirectory(atPath: from.path).filter { $0.hasSuffix(".jpg") }.sorted(), context = CIContext()
let request = VNGeneratePersonSegmentationRequest(), handler = VNSequenceRequestHandler()
(request.qualityLevel, request.outputPixelFormat) = (.balanced, kCVPixelFormatType_OneComponent8)
for name in names {
    try autoreleasepool {
        guard let picture = CIImage(contentsOf: from.appending(path: name)) else { return }
        try handler.perform([request], on: picture)
        guard let mask = request.results?.first?.pixelBuffer else { return }
        try context.writePNGRepresentation(of: CIImage(cvPixelBuffer: mask), to: to.appending(path: name.replacingOccurrences(of: ".jpg", with: ".png")), format: .L8, colorSpace: CGColorSpace(name: CGColorSpace.linearGray)!)
    }
}
print(names.count, "cut out")
