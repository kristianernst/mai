import AppKit
import CoreImage
// Crisp icons for Juju. Everything is drawn at 4096 and scaled down once. Usage: draw2 folder
let out = CommandLine.arguments[1], S: CGFloat = 4096, rgb = CGColorSpace(name: CGColorSpace.sRGB)!
func hex(_ v: UInt32, _ a: CGFloat = 1) -> CGColor { CGColor(colorSpace: rgb, components: [CGFloat(v >> 16 & 255) / 255, CGFloat(v >> 8 & 255) / 255, CGFloat(v & 255) / 255, a])! }
func canvas(_ w: Int, _ h: Int, opaque: Bool = false) -> CGContext { let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: rgb, bitmapInfo: opaque ? CGImageAlphaInfo.noneSkipLast.rawValue : CGImageAlphaInfo.premultipliedLast.rawValue)!; c.interpolationQuality = .high; return c }
func load(_ p: String) -> CGImage { NSImage(contentsOfFile: p)!.cgImage(forProposedRect: nil, context: nil, hints: nil)! }
let ci = CIContext()
func render(_ i: CIImage, _ e: CGRect) -> CGImage { ci.createCGImage(i, from: e, format: .RGBA8, colorSpace: rgb)! }
func blur(_ i: CGImage, _ r: Double) -> CGImage { let c = CIImage(cgImage: i); return render(c.clampedToExtent().applyingGaussianBlur(sigma: r).cropped(to: c.extent), c.extent) }
func save(_ i: CGImage, _ p: String) { try! NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: p)) }
let full = CGRect(x: 0, y: 0, width: S, height: S)

/// Cleaner coat: lighter shadows and a little less noise between the hairs. Eyes and edges keep their bite.
func groomed(_ i: CGImage, lift: Double) -> CGImage {
    let c = CIImage(cgImage: i)
    let soft = c.clampedToExtent().applyingFilter("CIMedianFilter").applyingFilter("CINoiseReduction", parameters: ["inputNoiseLevel": 0.045, "inputSharpness": 0.55]).cropped(to: c.extent)
    let light = soft.applyingFilter("CIHighlightShadowAdjust", parameters: ["inputShadowAmount": lift, "inputHighlightAmount": 1.0])
        .applyingFilter("CIColorControls", parameters: ["inputSaturation": 1.08, "inputContrast": 1.04, "inputBrightness": 0.015])
    return render(light.applyingFilter("CIBlendWithAlphaMask", parameters: ["inputBackgroundImage": CIImage.empty(), "inputMaskImage": c]), c.extent)
}
func arch(_ r: CGFloat, _ cy: CGFloat) -> CGPath { let p = CGMutablePath(); p.move(to: CGPoint(x: S / 2 - r, y: -300)); p.addLine(to: CGPoint(x: S / 2 - r, y: cy)); p.addArc(center: CGPoint(x: S / 2, y: cy), radius: r, startAngle: .pi, endAngle: 0, clockwise: true); p.addLine(to: CGPoint(x: S / 2 + r, y: -300)); return p }

struct Icon { let name: String, cat: String, middle: UInt32, edge: UInt32, tubes: [(UInt32, CGFloat)], width: CGFloat, side: CGFloat, y: CGFloat, lift: Double }
let icons = [
    Icon(name: "m-night", cat: "stereo", middle: 0x4A1766, edge: 0x160720, tubes: [(0xFFA02E, 1590)], width: 215, side: 4480, y: -470, lift: 0),
    Icon(name: "m-night-pink", cat: "stereo", middle: 0x3A1560, edge: 0x12061C, tubes: [(0xFF3D77, 1590)], width: 215, side: 4480, y: -470, lift: 0),
    Icon(name: "m-sun", cat: "stereo", middle: 0xFFB52E, edge: 0xFF7A1A, tubes: [(0xFFF6E2, 1590)], width: 200, side: 4480, y: -470, lift: 0),
    Icon(name: "chirp-night", cat: "chirp", middle: 0xFFC23D, edge: 0xFF8A1F, tubes: [(0xFFF6E2, 1660)], width: 200, side: 4350, y: -230, lift: 0),
    Icon(name: "m-blue", cat: "stereo", middle: 0x4C7DFF, edge: 0x2340D8, tubes: [(0xFFFFFF, 1590)], width: 200, side: 4480, y: -470, lift: 0)]
let cats = ["stereo": load("clean-stereo.png"), "chirp": load("clean-chirp.png")]
for m in icons {
    let c = canvas(4096, 4096)
    c.drawRadialGradient(CGGradient(colorsSpace: rgb, colors: [hex(m.middle), hex(m.edge)] as CFArray, locations: [0, 1])!, startCenter: CGPoint(x: S / 2, y: 2100), startRadius: 0, endCenter: CGPoint(x: S / 2, y: 2100), endRadius: 2900, options: .drawsAfterEndLocation)
    let cy: CGFloat = 1980, isNight = m.name.hasPrefix("m-night")
    if isNight {
        let glow = canvas(1024, 1024); glow.scaleBy(x: 0.25, y: 0.25)
        for (t, r) in m.tubes { glow.addPath(arch(r, cy)); glow.setStrokeColor(hex(t)); glow.setLineWidth(m.width); glow.strokePath() }
        c.saveGState(); c.setBlendMode(.screen); c.setAlpha(0.75); c.draw(blur(glow.makeImage()!, 34), in: full); c.restoreGState()
    }
    for (t, r) in m.tubes {
        func stroke(_ color: CGColor, _ w: CGFloat, _ dr: CGFloat = 0) { c.addPath(arch(r + dr, cy)); c.setStrokeColor(color); c.setLineWidth(w); c.strokePath() }
        if isNight { stroke(hex(t), m.width); stroke(hex(0xFFFFFF, 0.28), m.width * 0.5); stroke(hex(0xFFFFFF, 0.75), m.width * 0.16) } else { stroke(hex(t, 0.94), m.width) }
    }
    let box = CGRect(x: (S - m.side) / 2, y: m.y, width: m.side, height: m.side)
    c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -70), blur: 190, color: hex(0x2A0010, isNight ? 0.7 : 0.38)); c.draw(cats[m.cat]!, in: box); c.restoreGState()
    // Down to 1024 in one step, then a touch of sharpening.
    let small = CIImage(cgImage: c.makeImage()!).applyingFilter("CILanczosScaleTransform", parameters: ["inputScale": 0.25, "inputAspectRatio": 1.0])
        .applyingFilter("CIUnsharpMask", parameters: ["inputRadius": 1.6, "inputIntensity": 0.55])
    let flat = canvas(1024, 1024, opaque: true); flat.draw(render(small, CGRect(x: 0, y: 0, width: 1024, height: 1024)), in: CGRect(x: 0, y: 0, width: 1024, height: 1024))
    save(flat.makeImage()!, "\(out)/crisp-\(m.name).png")
}
let b = canvas(2000, 640); b.setFillColor(hex(0xE9EBEF)); b.fill(CGRect(x: 0, y: 0, width: 2000, height: 640))
for (i, m) in icons.enumerated() {
    let icon = load("\(out)/crisp-\(m.name).png")
    func put(_ x: CGFloat, _ y: CGFloat, _ s: CGFloat) { b.saveGState(); b.addPath(CGPath(roundedRect: CGRect(x: x, y: y, width: s, height: s), cornerWidth: s * 0.225, cornerHeight: s * 0.225, transform: nil)); b.clip(); b.draw(icon, in: CGRect(x: x, y: y, width: s, height: s)); b.restoreGState() }
    let x = 25 + CGFloat(i) * 395
    put(x, 240, 370); put(x, 40, 170); put(x + 190, 60, 120); put(x + 325, 90, 45)
}
save(b.makeImage()!, "\(out)/crisp.png")
