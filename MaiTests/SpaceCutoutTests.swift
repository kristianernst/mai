import CoreGraphics
import CoreVideo
import Metal
import Synchronization
import XCTest
import simd
@testable import Mai

/// The outline of a drawn dancer, whose true shape is known. How close it is on rendered footage is measured in research/space.
final class SpaceCutoutTests: XCTestCase {
    private static let device = MTLCreateSystemDefaultDevice()
    private static let library: (any MTLLibrary)? = ProcessInfo.processInfo.environment["CUTOUT_LIBRARY"].flatMap { try? device?.makeLibrary(URL: URL(fileURLWithPath: $0)) } ?? device?.makeDefaultLibrary()

    private func cutter() throws -> Cutter {
        guard let device = Self.device, let library = Self.library else { throw XCTSkip("no Metal here") }
        return try Cutter(device: device, library: library)
    }

    // MARK: - A dancer made of thick lines

    private struct Paint { var room = CGColor(red: 0.75, green: 0.70, blue: 0.66, alpha: 1), person = CGColor(red: 0.2, green: 0.3, blue: 0.55, alpha: 1); var extras = [(CGRect, CGColor)]() }

    /// A person in the middle, mirrored like all joints. `reach` lifts the right arm from hanging to level.
    private func body(at x: Float = 0.375, reach: Float = 0) -> BodyPose {
        var b = BodyPose()
        let hand = SIMD2<Float>(0.06 + 0.14 * reach, 0.40 + 0.22 * reach), elbow = SIMD2<Float>(0.06 + 0.04 * reach, 0.51 + 0.11 * reach)
        let places: [(BodyPose.Joint, Float, Float)] = [
            (.head, 0, 0.74), (.neck, 0, 0.64), (.root, 0, 0.44), (.leftShoulder, -0.055, 0.63), (.leftElbow, -0.06, 0.51), (.leftWrist, -0.06, 0.40), (.leftHip, -0.035, 0.44), (.leftKnee, -0.04, 0.28), (.leftAnkle, -0.045, 0.12),
            (.rightShoulder, 0.055, 0.63), (.rightElbow, elbow.x, elbow.y), (.rightWrist, hand.x, hand.y), (.rightHip, 0.035, 0.44), (.rightKnee, 0.04, 0.28), (.rightAnkle, 0.045, 0.12)
        ]
        for (joint, dx, y) in places { b[joint] = SIMD3(x + dx, y, 0.9) }
        return b
    }

    private func draw(_ bodies: [BodyPose], _ height: Int, isMask: Bool, paint: Paint = Paint(), faint: Set<BodyPose.Joint> = [], width: Int? = nil) -> CVPixelBuffer {
        let w = width ?? height * 3 / 4, h = CGFloat(height), aspect = CGFloat(w) / h; var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, w, height, isMask ? kCVPixelFormatType_OneComponent8 : kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:], kCVPixelBufferMetalCompatibilityKey: true] as CFDictionary, &made)
        let b = made!
        CVPixelBufferLockBaseAddress(b, [])
        defer { CVPixelBufferUnlockBaseAddress(b, []) }
        let c = CGContext(data: CVPixelBufferGetBaseAddress(b), width: w, height: height, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(b), space: isMask ? CGColorSpaceCreateDeviceGray() : CGColorSpace(name: CGColorSpace.sRGB)!,
                          bitmapInfo: isMask ? CGImageAlphaInfo.none.rawValue : CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        c.setFillColor(isMask ? CGColor(gray: 0, alpha: 1) : paint.room)
        c.fill(CGRect(x: 0, y: 0, width: w, height: height))
        // In heights of the picture, not mirrored, y up.
        for (box, colour) in paint.extras { c.setFillColor(isMask ? CGColor(gray: 1, alpha: 1) : colour); c.fill(CGRect(x: box.minX * h, y: box.minY * h, width: box.width * h, height: box.height * h)) }
        c.setLineCap(.round)
        for body in bodies {
            func spot(_ j: BodyPose.Joint) -> CGPoint { CGPoint(x: (aspect - CGFloat(body[j].x)) * h, y: CGFloat(body[j].y) * h) }
            for (a, z, wide) in [(BodyPose.Joint.neck, BodyPose.Joint.root, 0.10), (.leftShoulder, .leftElbow, 0.045), (.leftElbow, .leftWrist, 0.04), (.rightShoulder, .rightElbow, 0.045), (.rightElbow, .rightWrist, 0.04),
                                 (.leftShoulder, .rightShoulder, 0.05), (.leftHip, .leftKnee, 0.055), (.leftKnee, .leftAnkle, 0.045), (.rightHip, .rightKnee, 0.055), (.rightKnee, .rightAnkle, 0.045), (.neck, .head, 0.05)] {
                c.setStrokeColor(isMask ? CGColor(gray: faint.contains(z) ? 0.1 : 1, alpha: 1) : paint.person)
                c.setLineWidth(wide * h)
                c.strokeLineSegments(between: [spot(a), spot(z)])
            }
            c.setFillColor(isMask ? CGColor(gray: 1, alpha: 1) : paint.person)
            c.fillEllipse(in: CGRect(origin: spot(.head), size: .zero).insetBy(dx: -0.04 * h, dy: -0.055 * h))
        }
        return b
    }

    private func places(_ bodies: [BodyPose]) -> [SIMD2<Float>] { bodies.flatMap { b in BodyPose.Joint.allCases.map { SIMD2(1 - b[$0].x / 0.75, 1 - b[$0].y) } } }

    /// One picture through the cutter. `at` reads the outline at a place on screen, mirrored, like the joints.
    private func cut(_ cutter: Cutter, _ bodies: [BodyPose], mask: CVPixelBuffer?, paint: Paint = Paint(), shown: Paint? = nil, presence: Float = 1) -> Outline {
        let picture = draw(bodies, 720, isMask: false, paint: shown ?? paint), done = expectation(description: "cut"), got = Mutex<Outline?>(nil)
        cutter.cut(.init(picture: picture, mask: mask, islands: mask.map { Islands($0, places: places(bodies)) }, bodies: bodies, presence: presence)) { matte, _ in
            let outline = matte.map(Outline.init)
            got.withLock { $0 = outline }
            done.fulfill()
        }
        wait(for: [done], timeout: 10)
        return got.withLock { $0 } ?? Outline()
    }

    private struct Outline: Sendable {
        var values = [UInt8](), width = 0, height = 0
        init() {}
        init(_ b: CVPixelBuffer) {
            (width, height) = (CVPixelBufferGetWidth(b), CVPixelBufferGetHeight(b))
            CVPixelBufferLockBaseAddress(b, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(b, .readOnly) }
            let base = CVPixelBufferGetBaseAddress(b)!.assumingMemoryBound(to: UInt8.self), row = CVPixelBufferGetBytesPerRow(b)
            values = (0..<height).flatMap { y in (0..<width).map { base[y * row + $0] } }
        }
        func at(_ x: Float, _ y: Float) -> Float {
            guard !values.isEmpty else { return -1 }
            let i = min(width - 1, max(0, width - 1 - Int(x * Float(height)))), j = min(height - 1, max(0, Int((1 - y) * Float(height))))
            return Float(values[j * width + i]) / 255
        }
        func at(_ b: BodyPose, _ j: BodyPose.Joint) -> Float { at(b[j].x, b[j].y) }
        var share: Float { values.isEmpty ? 0 : Float(values.count { $0 > 100 }) / Float(values.count) }
    }

    // MARK: - The outline

    func testTheOutlineIsThePerson() throws {
        let cutter = try cutter(), person = body(reach: 1)
        var outline = Outline()
        for _ in 0..<4 { outline = cut(cutter, [person], mask: draw([person], 512, isMask: true)) }
        for joint in BodyPose.Joint.allCases { XCTAssertGreaterThan(outline.at(person, joint), 0.95, "\(joint)") }
        for (x, y) in [(0.1, 0.9), (0.65, 0.9), (0.2, 0.3), (0.375, 0.2), (0.6, 0.45)] as [(Float, Float)] { XCTAssertEqual(outline.at(x, y), 0, "\(x) \(y)") }
        // Between the legs is room, and nobody fills it in.
        XCTAssertEqual(outline.at(0.375, 0.16), 0)
    }

    func testCameraPlanar420vPictureCutsOutCleanly() throws {
        let cutter = try cutter(), person = body(reach: 1)
        var made: CVPixelBuffer?
        let status = CVPixelBufferCreate(nil, 540, 720, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                                         [kCVPixelBufferIOSurfacePropertiesKey: [:], kCVPixelBufferMetalCompatibilityKey: true] as CFDictionary, &made)
        XCTAssertEqual(status, kCVReturnSuccess)
        let picture = try XCTUnwrap(made)
        CVPixelBufferLockBaseAddress(picture, [])
        if let yBase = CVPixelBufferGetBaseAddressOfPlane(picture, 0) {
            memset(yBase, 140, CVPixelBufferGetBytesPerRowOfPlane(picture, 0) * CVPixelBufferGetHeightOfPlane(picture, 0))
        }
        if let uvBase = CVPixelBufferGetBaseAddressOfPlane(picture, 1) {
            memset(uvBase, 128, CVPixelBufferGetBytesPerRowOfPlane(picture, 1) * CVPixelBufferGetHeightOfPlane(picture, 1))
        }
        CVPixelBufferUnlockBaseAddress(picture, [])
        let mask = draw([person], 512, isMask: true)
        let done = expectation(description: "cut-420v"), got = Mutex<Outline?>(nil)
        cutter.cut(.init(picture: picture, mask: mask, islands: Islands(mask, places: places([person])), bodies: [person], presence: 1)) { matte, _ in
            let outline = matte.map(Outline.init)
            got.withLock { $0 = outline }
            done.fulfill()
        }
        wait(for: [done], timeout: 10)
        let outline = try XCTUnwrap(got.withLock { $0 })
        XCTAssertGreaterThan(outline.at(person, .root), 0.9)
        XCTAssertEqual(outline.at(0.1, 0.9), 0)
    }

    func testAnArmThatVisionLosesStaysForAMoment() throws {
        let cutter = try cutter(), person = body(reach: 1), whole = draw([person], 512, isMask: true), lost = draw([person], 512, isMask: true, faint: [.rightWrist, .rightElbow])
        for _ in 0..<5 { _ = cut(cutter, [person], mask: whole) }
        for n in 0..<5 { XCTAssertGreaterThan(cut(cutter, [person], mask: lost).at(0.375 + 0.15, 0.62), 0.6, "\(n)") }
        // Not for ever, in case Vision is right.
        var last = Outline()
        for _ in 0..<14 { last = cut(cutter, [person], mask: draw([person], 512, isMask: true, faint: [.rightWrist, .rightElbow])) }
        XCTAssertLessThan(last.at(0.375 + 0.15, 0.62), 0.3)
    }

    func testWithoutAMaskTheOutlineGoesWithTheJoints() throws {
        let cutter = try cutter()
        var x: Float = 0.30
        for _ in 0..<4 { _ = cut(cutter, [body(at: x)], mask: draw([body(at: x)], 512, isMask: true)) }
        for _ in 0..<2 {
            x += 0.025
            let outline = cut(cutter, [body(at: x)], mask: nil)
            for joint in [BodyPose.Joint.head, .root, .leftWrist, .rightWrist, .leftAnkle, .rightAnkle] { XCTAssertGreaterThan(outline.at(body(at: x), joint), 0.9, "\(joint)") }
            XCTAssertLessThan(outline.at(x - 0.06 - 0.035, 0.45), 0.1)
        }
    }

    func testALampBehindAHandStaysInTheRoomAndABallInItComesAlong() throws {
        let cutter = try cutter(), lamp = (CGRect(x: 0.75 - 0.72, y: 0.60, width: 0.10, height: 0.12), CGColor(red: 1, green: 0.97, blue: 0.9, alpha: 1))
        let ball = (CGRect(x: 0.75 - 0.72, y: 0.60, width: 0.10, height: 0.12), CGColor(red: 0.9, green: 0.15, blue: 0.1, alpha: 1))
        // The lamp has always been there, and Vision knew better while the arm hung down.
        for _ in 0..<12 { _ = cut(cutter, [body(at: 0.42)], mask: draw([body(at: 0.42)], 512, isMask: true), shown: Paint(extras: [lamp])) }
        let up = body(at: 0.42, reach: 1)
        var outline = Outline()
        for _ in 0..<3 { outline = cut(cutter, [up], mask: draw([up], 512, isMask: true, paint: Paint(extras: [lamp])), shown: Paint(extras: [lamp])) }
        XCTAssertGreaterThan(outline.at(up, .rightWrist), 0.95)
        XCTAssertLessThan(outline.at(0.69, 0.70), 0.05)
        // A red ball in the same place doesn't look like the room did.
        for _ in 0..<3 { outline = cut(cutter, [up], mask: draw([up], 512, isMask: true, paint: Paint(extras: [ball])), shown: Paint(extras: [ball])) }
        XCTAssertGreaterThan(outline.at(0.69, 0.70), 0.9)
    }

    func testNobodyLeavesNothingBehind() throws {
        let cutter = try cutter(), person = body()
        for _ in 0..<4 { _ = cut(cutter, [person], mask: draw([person], 512, isMask: true)) }
        XCTAssertEqual(cut(cutter, [], mask: draw([], 512, isMask: true), presence: 0.4).share, 0)
        XCTAssertEqual(cut(cutter, [], mask: nil, presence: 0).share, 0)
    }

    /// Vision still sees something where the last of them was. They fade out of it all the same.
    func testWhoeverLeavesFades() throws {
        let cutter = try cutter(), person = body(), mask = draw([person], 512, isMask: true)
        for _ in 0..<3 { _ = cut(cutter, [person], mask: mask) }
        XCTAssertEqual(cut(cutter, [person], mask: mask, presence: 0.4).at(person, .root), 0.4, accuracy: 0.05)
        XCTAssertEqual(cut(cutter, [person], mask: mask, presence: 0).share, 0)
    }

    func testNothingOfTheRoomStaysAfterSpace() throws {
        let cutter = try cutter(), person = body()
        XCTAssertTrue(cutter.isEmpty)
        for _ in 0..<3 { _ = cut(cutter, [person], mask: draw([person], 512, isMask: true)) }
        XCTAssertFalse(cutter.isEmpty)
        cutter.forget()
        XCTAssertTrue(cutter.isEmpty)
        // And the next dance starts like the first.
        XCTAssertGreaterThan(cut(cutter, [person], mask: draw([person], 512, isMask: true)).at(person, .root), 0.9)
    }

    func testAPhoneThatTurnsAroundStartsOver() throws {
        let cutter = try cutter(), person = body()
        for _ in 0..<3 { _ = cut(cutter, [person], mask: draw([person], 512, isMask: true)) }
        let done = expectation(description: "wide"), size = Mutex(SIMD2<Int>.zero), wide = draw([], 720, isMask: false, width: 960)
        // The old outline doesn't fit, and without a mask there's nothing to go by.
        cutter.cut(.init(picture: wide, mask: nil, islands: nil, bodies: [])) { matte, _ in XCTAssertNil(matte) }
        cutter.cut(.init(picture: wide, mask: draw([], 384, isMask: true, width: 512), islands: nil, bodies: [])) { matte, _ in
            if let matte { size.withLock { $0 = SIMD2(CVPixelBufferGetWidth(matte), CVPixelBufferGetHeight(matte)) } }
            done.fulfill()
        }
        wait(for: [done], timeout: 10)
        XCTAssertEqual(size.withLock { $0 }, SIMD2(960, 720))
    }

    /// Whoever closes the dance doesn't wait for the graphics chip. The worst moment is the one when it hands the last picture back.
    func testLeavingWhileAPictureComesBackIsFine() throws {
        let person = body(), pictures = (0..<4).map { _ in draw([person], 360, isMask: false) }, mask = draw([person], 256, isMask: true)
        for _ in 0..<400 {
            try autoreleasepool {
                var cutter: Cutter? = try cutter()
                let back = DispatchSemaphore(value: 0)
                for picture in pictures { cutter?.cut(.init(picture: picture, mask: mask, islands: nil, bodies: [person])) { _, _ in back.signal() } }
                for _ in pictures { XCTAssertEqual(back.wait(timeout: .now() + 10), .success) }
                cutter = nil
            }
        }
    }

    // MARK: - Who counts

    func testOnlyPeopleCount() {
        let lamp = Paint(extras: [(CGRect(x: 0.05, y: 0.8, width: 0.04, height: 0.05), CGColor(gray: 1, alpha: 1))]), one = body(at: 0.25), two = body(at: 0.55)
        func keeps(_ islands: Islands, _ x: Float, _ y: Float) -> Bool { islands.keep[Int((1 - y) * Float(Islands.height)) * Islands.width + Int((1 - x / 0.75) * Float(Islands.width))] > 0 }
        let islands = Islands(draw([one, two], 512, isMask: true, paint: lamp), places: places([one]))
        // Joints for only one of them. The other one is large enough to be somebody.
        XCTAssertTrue(keeps(islands, 0.25, 0.5))
        XCTAssertTrue(keeps(islands, 0.55, 0.5))
        XCTAssertFalse(keeps(islands, 0.75 - 0.07, 0.825))
        XCTAssertGreaterThan(islands.share, 0.1)
        XCTAssertEqual(Islands(draw([], 512, isMask: true), places: []).share, 0)
    }

    func testJointsOutsideOfThePictureAreFine() {
        for x: Float in [-0.6, -0.04, 0.74, 0.79, 1.5, .nan, .infinity] {
            var person = body(at: 0.6)
            person[.rightWrist] = SIMD3(x, x, 0.9)
            _ = Islands(draw([body(at: 0.6)], 512, isMask: true), places: places([person]))
        }
    }

    // MARK: - The line

    func testEveryPictureComesOnceInOrderWithItsOwnJoints() throws {
        let line = CutLine(cutter: try cutter()), feed = SpaceFeed(), got = Mutex([(time: Double, root: Float, isCut: Bool, presence: Float)]()), all = expectation(description: "all")
        all.expectedFulfillmentCount = 24
        feed.each = { dancer in
            got.withLock { $0.append((dancer.time, dancer.bodies.first?[.root].x ?? -1, dancer.matte != nil, dancer.presence)) }
            all.fulfill()
        }
        line.feed = feed
        for i in 0..<24 {
            let person = body(at: 0.3 + 0.004 * Float(i)), isHere = i < 12
            line.see(draw(isHere ? [person] : [], 720, isMask: false), at: 100 + Double(i) / 30, light: 0.5, hasJoints: true, drawn: draw(isHere ? [person] : [], 512, isMask: true))
            Thread.sleep(forTimeInterval: 0.02)
            line.know(isHere ? [person] : [], at: 100 + Double(i) / 30)
            Thread.sleep(forTimeInterval: 0.03)
        }
        wait(for: [all], timeout: 10)
        for (i, one) in got.withLock({ $0 }).enumerated() {
            XCTAssertEqual(one.time, 100 + Double(i) / 30, accuracy: 0.0001)
            XCTAssertEqual(one.root, i < 12 ? 0.3 + 0.004 * Float(i) : -1, accuracy: 0.0001)
            XCTAssertTrue(one.isCut || i == 0)
        }
        XCTAssertEqual(got.withLock { $0 }.last!.presence, 0, accuracy: 0.3)
    }

    /// Two pictures are on their way, and the joints of the second one are found first.
    func testJointsBelongToTheirOwnPicture() throws {
        let line = CutLine(cutter: try cutter()), feed = SpaceFeed(), got = Mutex([Float]()), both = expectation(description: "both")
        both.expectedFulfillmentCount = 2
        feed.each = { dancer in got.withLock { $0.append(dancer.bodies.first?[.root].x ?? -1) }; both.fulfill() }
        line.feed = feed
        let people = [body(at: 0.3), body(at: 0.45)]
        for (i, person) in people.enumerated() { line.see(draw([person], 720, isMask: false), at: 5 + Double(i) / 30, light: 0.5, hasJoints: true, drawn: draw([person], 512, isMask: true)) }
        for i in [1, 0] { line.know([people[i]], at: 5 + Double(i) / 30) }
        wait(for: [both], timeout: 10)
        XCTAssertEqual(got.withLock { $0 }, [0.3, 0.45])
    }

    func testNothingHappensWhileNobodyListens() throws {
        let line = CutLine(cutter: try cutter()), feed = SpaceFeed()
        weak var kept: CVPixelBuffer?
        autoreleasepool {
            let picture = draw([body()], 720, isMask: false)
            kept = picture
            line.see(picture, at: 1, light: 0.5, hasJoints: true)
            line.know([body()], at: 1)
        }
        XCTAssertNil(kept)
        // And everything is let go of as soon as the stage closes.
        line.feed = feed
        autoreleasepool {
            let picture = draw([body()], 720, isMask: false)
            kept = picture
            line.see(picture, at: 2, light: 0.5, hasJoints: true, drawn: draw([body()], 512, isMask: true))
            line.know([body()], at: 2)
        }
        Thread.sleep(forTimeInterval: 0.4)
        XCTAssertNotNil(kept)
        line.feed = nil
        Thread.sleep(forTimeInterval: 0.2)
        XCTAssertNil(feed.dancer(at: 9))
        XCTAssertNil(kept)
    }
}
