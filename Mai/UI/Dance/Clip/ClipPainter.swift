import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import simd

/// Turns one picture of the film into one picture of the clip. The player and the file use the same one.
struct ClipPainter: @unchecked Sendable {
    /// A name comes in on a beat and leaves on one.
    struct Card { var title: ClipWords.Title, from: Double, to: Double }

    var camera: ClipCamera
    var cards = [Card]()
    var credit: CIImage?

    private static let sheet = CGRect(origin: .zero, size: ClipSheet.size)

    /// When each world in the clip is named: once it's there, on the first beat of a bar, or on the drop if that's close.
    static func timetable(_ review: DanceReview, _ cut: DanceReview.Cut) -> [(scene: DanceTake.Scene, from: Double, to: Double)] {
        let notes = review.take.notes
        guard !notes.isEmpty else { return [] }
        let shown = cut.parts.flatMap { part in notes[review.take.index(at: part.start)..<review.take.index(at: part.end)] }.compactMap { note in cut.time(of: note.time).map { (note: note, time: $0) } }
        let bars = review.bars.compactMap(cut.time).sorted(), beats = review.beats.compactMap(cut.time).sorted(), drops = review.events.filter { $0.kind == .drop }.compactMap { cut.time(of: $0.time) }
        var table = [(scene: DanceTake.Scene, from: Double, to: Double)]()
        for (i, now) in shown.enumerated() where now.note.scene.aura != nil && now.note.scene != (i > 0 ? shown[i - 1].note.scene : nil) {
            let next = shown[i...].first { $0.note.scene != now.note.scene }?.time ?? cut.length
            // Worlds need a moment to arrive.
            let ready = shown[i...].first { $0.time >= now.time + 0.4 && ($0.note.through == 0 || $0.note.through > 0.6) }?.time ?? now.time
            let arrives = i == 0 && review.events.first?.kind == .liftOff && cut.parts[0].start < 1 ? max(ready, cut.time(of: 1.3) ?? ready) : ready
            let from = drops.first { $0 >= arrives - 0.05 && $0 < arrives + 4.5 } ?? bars.first { $0 >= arrives - 0.05 && $0 < arrives + 0.85 }
                ?? beats.first { $0 >= arrives - 0.05 } ?? arrives
            // Two bars to read it, and a clean picture afterwards.
            let to = min(next, cut.length, bars.first { $0 >= from + 3.4 } ?? from + 4)
            if to - from > 1.4 { table.append((now.note.scene, from, min(to, from + 5))) }
        }
        return table
    }

    /// Everything that's written on this cut, set and drawn.
    @MainActor
    static func make(_ review: DanceReview, _ cut: DanceReview.Cut) -> ClipPainter {
        let take = review.take
        guard !take.notes.isEmpty else { return ClipPainter(camera: ClipCamera(take, cut.parts)) }
        var painter = ClipPainter(camera: ClipCamera(take, cut.parts))
        painter.cards = timetable(review, cut).compactMap { row in
            let isLow = painter.camera.meetsFace(take, ClipWords.high, cut.film(row.from), cut.film(row.from) + row.to - row.from)
            return ClipWords.title(row.scene, isLow: isLow).map { Card(title: $0, from: row.from, to: row.to) }
        }
        let isInSpace = cut.parts.contains { part in take.notes[take.index(at: part.start)...take.index(at: part.end)].contains { $0.scene.aura != nil } }
        painter.credit = ClipWords.credit(in: painter.camera.quietSpot(take, cut.parts), isInSpace: isInSpace)
        return painter
    }

    /// `time` is in the clip, `film` in the film.
    func paint(_ picture: CIImage, at time: Double, film: Double) -> CIImage {
        var page = camera.frame(picture, at: film)
        for card in cards where time >= card.from && time < card.to { page = title(card, at: time, over: page) }
        if let credit { page = credit.composited(over: page) }
        return grain(page, Int((time * ClipSheet.rate).rounded())).cropped(to: Self.sheet)
    }

    /// The finest grain, new in every picture. Without it, dark skies break into steps once an app squeezes them.
    private func grain(_ page: CIImage, _ index: Int) -> CIImage {
        let step = 2.4 / 255, shift = CGAffineTransform(translationX: -CGFloat(index * 7919 % 4001), y: -CGFloat(index * 104_729 % 3989))
        guard let noise = CIFilter.randomGenerator().outputImage?.transformed(by: shift).cropped(to: Self.sheet) else { return page }
        let fine = noise.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: step, y: step, z: 0, w: 0), "inputGVector": CIVector(x: step, y: step, z: 0, w: 0), "inputBVector": CIVector(x: step, y: step, z: 0, w: 0),
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputBiasVector": CIVector(x: -step, y: -step, z: -step, w: 0)
        ])
        return fine.applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: page.applyingFilter("CILinearToSRGBToneCurve")]).applyingFilter("CISRGBToneCurveToLinear")
    }

    /// Light runs along the name and leaves it standing. The song follows.
    private func title(_ card: Card, at time: Double, over page: CIImage) -> CIImage {
        let since = time - card.from, left = card.to - time
        let out = CGFloat(min(1, max(0, left / 0.3)))
        func ease(_ delay: Double, _ length: Double) -> CGFloat {
            let k = min(1, max(0, (since - delay) / length))
            return CGFloat(1 - pow(1 - k, 3))
        }
        let edge: CGFloat = 130, run = ease(0, 0.62), from = card.title.left - edge, to = card.title.right + 20
        let front = from + (to - from) * run
        let sweep = CIFilter.linearGradient()
        (sweep.point0, sweep.point1) = (CGPoint(x: front, y: 0), CGPoint(x: front + edge, y: 0))
        (sweep.color0, sweep.color1) = (.white, .clear)
        let lit = card.title.name.applyingFilter("CISourceInCompositing", parameters: [kCIInputBackgroundImageKey: sweep.outputImage ?? CIImage(color: .white)])
        let fade = ease(0.22, 0.5)

        var page = page
        // What just caught light still glows for a moment, brightest where the light is right now.
        let heat = CGFloat(exp(-since * 2.4)) * out
        if heat > 0.02 {
            let light = card.title.glow, tinted = lit.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: light.red, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: light.green, z: 0, w: 0), "inputBVector": CIVector(x: 0, y: 0, z: light.blue, w: 0)
            ])
            let spark = CIFilter.gaussianGradient()
            (spark.center, spark.radius) = (CGPoint(x: front + edge * 0.6, y: ClipSheet.size.height - card.title.middle), 260)
            (spark.color0, spark.color1) = (CIColor(red: light.red, green: light.green, blue: light.blue, alpha: 0.6 * (1 - run)), .clear)
            // A gradient from nothing to nothing gives no picture at all.
            for (halo, share) in [(tinted.applyingGaussianBlur(sigma: 9), 1.2 * heat), (tinted.applyingGaussianBlur(sigma: 40), 2.2 * heat), (spark.outputImage ?? .empty(), 1)] {
                page = halo.cropped(to: Self.sheet).faded(share).applyingFilter("CILinearDodgeBlendMode", parameters: [kCIInputBackgroundImageKey: page])
            }
        }
        page = lit.faded(out).composited(over: page)
        if let song = card.title.song, fade > 0 {
            page = song.transformed(by: CGAffineTransform(translationX: 0, y: -10 * (1 - fade))).faded(fade * out).composited(over: page)
        }
        return page
    }
}

extension CIImage {
    func faded(_ alpha: CGFloat) -> CIImage {
        alpha == 1 ? self : applyingFilter("CIColorMatrix", parameters: [
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: alpha)
        ])
    }
}

/// Holds an upright frame around everybody, as close as it can. Somebody small in the middle of space gets lost
/// on a phone, and a film from an open phone is wider than what people post.
struct ClipCamera: Sendable {
    private let aspect: Float
    /// The frame in heights of the film: how high it is, where it begins at the bottom, and its middle at each picture.
    private var high: Float = 1, bottom: Float = 0
    private var middle = [Float](), times = [Double]()

    static let upright = Float(ClipSheet.size.width / ClipSheet.size.height)

    /// What has to be in one picture.
    private struct Figure { var person: ClosedRange<Float>, all: ClosedRange<Float>, crown: Float, reach: Float, feet: Float }

    init(_ take: DanceTake, _ parts: [DanceReview.Part]) {
        aspect = take.aspect
        high = min(1, aspect / Self.upright)
        guard !take.notes.isEmpty else { return }
        let notes = parts.flatMap { take.notes[take.index(at: $0.start)...take.index(at: $0.end)] }.sorted { $0.time < $1.time }
        let figures = notes.map { Self.figure($0, in: take) }, known = figures.compactMap { $0 }
        guard aspect.isFinite, known.count * 2 > notes.count, let first = known.first else { return }

        // A hand may leave for a moment, a head never.
        func most(_ values: [Float], _ share: Double) -> Float { values.sorted()[min(values.count - 1, Int(Double(values.count) * share))] }
        let wide = most(known.map { $0.all.upperBound - $0.all.lowerBound }, 0.7), crown = most(known.map(\.crown), 0.5), feet = most(known.map(\.feet), 0.5)
        let tallest = most(known.map(\.reach), 0.97) - feet
        high = min(1.42, max(0.68, wide / Self.upright, tallest / 0.84, (crown - feet) / 0.64))
        high = min(high, aspect / Self.upright)
        // The head goes right below the name.
        let ground = crown + 0.02 - high * (1 - 0.235)
        bottom = high >= 1 ? 0 : min(1 - high, max(0, min(ground, feet - 0.05)))

        let width = high * Self.upright, reach = 36
        guard width < aspect - 0.005 else { return }
        times = notes.map(\.time)
        var last = first
        let steady = figures.map { figure in last = figure ?? last; return last }
        // A calm hand: it knows what comes next, so it never has to hurry. It doesn't pan across a cut.
        middle = steady.indices.map { i in
            var sum: Float = 0, all: Float = 0
            for j in max(0, i - reach)...min(steady.count - 1, i + reach) where abs(times[j] - times[i]) < 1.5 {
                let d = Float(j - i) / Float(reach) * 2.4, w = exp(-d * d / 2)
                (sum, all) = (sum + w * (steady[j].all.lowerBound + steady[j].all.upperBound) / 2, all + w)
            }
            // The dancer matters more when there isn't room for both.
            let person = steady[i].person, fair = person.upperBound - person.lowerBound < width ? min(person.lowerBound + width / 2, max(person.upperBound - width / 2, sum / all)) : sum / all
            return min(aspect - width / 2, max(width / 2, fair))
        }
        // Keeping somebody in may jerk the frame. Smooth that as well.
        for order in [Array(middle.indices.dropFirst()), Array(middle.indices.dropLast().reversed())] {
            let step = order.first == 1 ? -1 : 1
            for i in order where abs(times[i] - times[i + step]) < 0.5 { middle[i] += (middle[i + step] - middle[i]) * 0.8 }
        }
    }

    private static func figure(_ note: DanceTake.Note, in take: DanceTake) -> Figure? {
        guard let body = note.body, let torso = body.torso else { return nil }
        let unit = torso / take.frame.height, air = 0.2 * unit
        let points = BodyPose.Joint.allCases.filter { body.sees($0) }.map { take.place(body.point($0)) }
        guard let low = points.map(\.x).min(), let high = points.map(\.x).max(), let top = points.map(\.y).max(), let feet = points.map(\.y).min() else { return nil }
        let person = max(0, low - air) ... max(max(0, low - air), min(take.aspect, high + air))
        let juju = take.place(SIMD2(note.juju.x, note.juju.floor)), half = note.juju.size * 0.48 / take.frame.height
        let all = min(person.lowerBound, max(0, juju.x - half)) ... max(person.upperBound, min(take.aspect, juju.x + half))
        return Figure(person: person, all: all, crown: take.place(body.point(.head)).y + 0.42 * unit, reach: top + 0.3 * unit, feet: min(feet - 0.1 * unit, juju.y))
    }

    /// Where a point of the film ends up on the sheet, y up.
    func place(_ picture: CGSize, at time: Double) -> CGAffineTransform {
        let scale = ClipSheet.size.height / (CGFloat(high) * picture.height), width = high * Self.upright
        let x = CGFloat((middle.isEmpty ? aspect / 2 : middle[nearest(time)]) - width / 2) * picture.height
        return CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: -x * scale, ty: -CGFloat(bottom) * picture.height * scale)
    }

    func frame(_ picture: CIImage, at time: Double) -> CIImage {
        let sheet = CGRect(origin: .zero, size: ClipSheet.size), place = place(picture.extent.size, at: time)
        var image = picture
        if abs(place.a - 1) > 0.0001 {
            // Keeps hair and stars crisp on the way up.
            image = picture.clampedToExtent().applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: place.a, kCIInputAspectRatioKey: 1])
                .cropped(to: picture.extent.applying(CGAffineTransform(scaleX: place.a, y: place.a)))
        }
        image = image.transformed(by: CGAffineTransform(translationX: place.tx, y: place.ty))
        let box = image.extent
        guard box.maxY < sheet.height - 2 else { return image.clampedToExtent().cropped(to: sheet) }
        // Too wide for an upright sheet. The sky goes on above, out of focus.
        let edge = min(260, box.height * 0.2)
        let strip = image.cropped(to: CGRect(x: sheet.minX, y: box.maxY - edge, width: sheet.width, height: edge - 4)), small: CGFloat = 0.1
        let sky = strip.transformed(by: CGAffineTransform(scaleX: small, y: small)).clampedToExtent().applyingGaussianBlur(sigma: 26)
            .transformed(by: CGAffineTransform(scaleX: 1 / small, y: 1 / small)).cropped(to: sheet)
        let ramp = CIFilter.smoothLinearGradient()
        (ramp.point0, ramp.point1, ramp.color0, ramp.color1) = (CGPoint(x: 0, y: box.maxY - 6), CGPoint(x: 0, y: box.maxY - edge), .clear, .white)
        return image.clampedToExtent().cropped(to: sheet).applyingFilter("CIBlendWithAlphaMask", parameters: [kCIInputBackgroundImageKey: sky, kCIInputMaskImageKey: (ramp.outputImage ?? CIImage(color: .white)).cropped(to: sheet)])
    }

    /// Whether a name above their head would cover it.
    func meetsFace(_ take: DanceTake, _ box: CGRect, _ from: Double, _ to: Double) -> Bool {
        take.notes[take.index(at: from)...take.index(at: to)].contains { face($0, take).map(box.intersects) ?? false }
    }

    /// Their face on the sheet, y down. Hair may touch a letter.
    private func face(_ note: DanceTake.Note, _ take: DanceTake) -> CGRect? {
        guard let body = note.body, let torso = body.torso else { return nil }
        let head = onSheet(body.point(.head), note, take), size = CGFloat(torso / take.frame.height) * take.size.height * place(take.size, at: note.time).a
        return CGRect(x: head.x - 0.28 * size, y: head.y - 0.26 * size, width: 0.56 * size, height: 0.6 * size)
    }

    /// Where a point of the camera's picture is on the sheet, y down.
    func onSheet(_ point: SIMD2<Float>, _ note: DanceTake.Note, _ take: DanceTake) -> CGPoint {
        let p = take.place(point), q = CGPoint(x: CGFloat(p.x) * take.size.height, y: CGFloat(p.y) * take.size.height).applying(place(take.size, at: note.time))
        return CGPoint(x: q.x, y: ClipSheet.size.height - q.y)
    }

    /// A place for the small print that's rarely crossed by anybody. As low as possible, and it stays there for the whole clip.
    func quietSpot(_ take: DanceTake, _ parts: [DanceReview.Part], for size: CGSize = ClipCredit.size, in area: CGRect = ClipSheet.low) -> CGRect {
        let notes = take.notes.isEmpty ? [] : parts.flatMap { take.notes[take.index(at: $0.start)...take.index(at: $0.end)] }
        var best = (spot: CGRect(x: area.minX, y: area.maxY - size.height, width: size.width, height: size.height), cost: CGFloat.infinity)
        guard !take.notes.isEmpty else { return best.spot }
        for x in [area.minX, area.maxX - size.width] {
            for up in stride(from: 0, through: area.height - size.height, by: 24) {
                let spot = CGRect(x: x, y: area.maxY - size.height - up, width: size.width, height: size.height)
                let crossed = notes.enumerated().reduce(CGFloat(0)) { $1.offset % 3 == 0 ? $0 + crossing(spot, $1.element, take) : $0 } * 3 / CGFloat(max(1, notes.count))
                let cost = crossed + up / 1200 + (x > area.minX ? 0.08 : 0)
                if cost < best.cost - 0.001 { best = (spot, cost) }
            }
        }
        return best.spot
    }

    /// 1 for a face, less for the rest of them.
    private func crossing(_ spot: CGRect, _ note: DanceTake.Note, _ take: DanceTake) -> CGFloat {
        let unit = take.size.height * place(take.size, at: note.time).a / CGFloat(take.frame.height)
        let feet = onSheet(SIMD2(note.juju.x, note.juju.floor), note, take), tall = CGFloat(note.juju.size) * unit
        // Juju's face is in the upper middle.
        if spot.intersects(CGRect(x: feet.x - 0.42 * tall, y: feet.y - 0.85 * tall, width: 0.84 * tall, height: 0.6 * tall)) { return 0.9 }
        var cost: CGFloat = spot.intersects(CGRect(x: feet.x - 0.6 * tall, y: feet.y - tall, width: 1.2 * tall, height: tall)) ? 0.35 : 0
        guard let body = note.body, let torso = body.torso else { return cost }
        if face(note, take).map(spot.intersects) == true { return 1 }
        let size = CGFloat(torso) * unit
        let wide = spot.insetBy(dx: -0.16 * size, dy: -0.1 * size)
        for (a, b) in BodyPose.lines.flatMap({ zip($0.0, $0.0.dropFirst()) }) where body.sees(a, b) {
            let p = onSheet(body.point(a), note, take), q = onSheet(body.point(b), note, take)
            if (0...6).contains(where: { let k = CGFloat($0) / 6; return wide.contains(CGPoint(x: p.x + (q.x - p.x) * k, y: p.y + (q.y - p.y) * k)) }) { cost += 0.3; break }
        }
        return cost
    }

    private func nearest(_ time: Double) -> Int {
        var low = 0, high = times.count - 1
        while low < high {
            let middle = (low + high) / 2
            if times[middle] < time { low = middle + 1 } else { high = middle }
        }
        return low
    }
}
