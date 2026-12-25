import simd

/// The part of the camera's picture that's on screen, in heights of the picture with y up.
struct DanceFrame: Equatable, Sendable {
    var left: Float = 0, right: Float = 0.75, bottom: Float = 0, top: Float = 1
    /// A vertical fold. Mai stands on one side of it.
    var fold: ClosedRange<Float>?

    var width: Float { right - left }
    var height: Float { top - bottom }

    /// What's left of a picture that fills a view, trimmed where something covers it.
    init(picture: Float, view: Float, fold: ClosedRange<Float>? = nil, floor: Float = 0) {
        let w = min(picture, view), h = min(1, picture / view)
        left = (picture - w) / 2
        right = left + w
        bottom = (1 - h) / 2 + floor * h
        top = (1 + h) / 2
        self.fold = fold.map { left + $0.lowerBound * w ... left + $0.upperBound * w }
    }

    init() {}
}

/// Where Mai stands in the picture, and how tall.
struct DanceSpot: Equatable, Sendable {
    var x: Float = 0.6, floor: Float = 0.06, size: Float = 0.3
    /// In front of their feet, for lack of room beside them.
    var isInFront = false

    /// How much of its own height Mai is wide, with room for a step to either side.
    static let breadth: Float = 1.4
    /// Mai's share of the square it's drawn in, and how far up that square the feet are.
    static let share: Float = 0.57, feet: Float = 0.2
    /// One unit of the model, in heights of Mai.
    static let unit: Float = 0.94

    /// Counts a bit of air around the face, so Mai is on its way before it matters.
    func covers(_ dancer: Dancer) -> Bool {
        !isBeside(dancer) && floor + size > Self.chin(of: dancer)
    }

    func isBeside(_ dancer: Dancer) -> Bool { abs(x - dancer.head.x) >= size * Self.breadth / 2 + dancer.headSize + dancer.span }

    private static func chin(of dancer: Dancer) -> Float { dancer.head.y - 1.6 * dancer.headSize }

    func fits(in frame: DanceFrame) -> Bool {
        let half = size * Self.breadth / 2
        guard x - half >= frame.left, x + half <= frame.right, floor >= frame.bottom, floor + size <= frame.top else { return false }
        guard let fold = frame.fold else { return true }
        return x + half <= fold.lowerBound || x - half >= fold.upperBound
    }

    /// Keep a good spot even when another person takes the lead. If someone ducks into
    /// it, try the gaps between faces, then the space below them, on either side of the fold.
    func avoidingFaces(of people: [Dancer], in frame: DanceFrame, current: DanceSpot?) -> DanceSpot {
        guard people.count > 1 else { return self }
        if let current, current.size >= size * 0.72, current.fits(in: frame), !people.contains(where: current.covers) { return current }
        if fits(in: frame), !people.contains(where: covers) { return self }

        let low = frame.bottom + 0.045 * frame.height, air = 0.02 * min(frame.width, frame.height)
        let minimum = min(0.14 * frame.height, 0.25 * frame.width, size)
        let preferred = current?.x ?? x
        var best: DanceSpot?
        // The gaps only change when the top of Juju's head drops below another chin.
        let tops = [low + size] + people.map { Self.chin(of: $0) - air }
        for top in tops.sorted(by: >) where top <= low + size {
            if let best, top - low < best.size { break }
            var blocked = people.filter { Self.chin(of: $0) - air < top }.map { person in
                let radius = person.headSize + person.span + air
                return (person.head.x - radius)...(person.head.x + radius)
            }
            if let fold = frame.fold { blocked.append(fold) }
            blocked.append(frame.right...frame.right)
            var left = frame.left
            for obstacle in blocked.sorted(by: { $0.lowerBound < $1.lowerBound }) {
                let right = min(frame.right, obstacle.lowerBound)
                defer { left = max(left, obstacle.upperBound) }
                let room = (right - left - 2 * air) / Self.breadth
                guard room >= minimum else { continue }
                // If everyone leans over the phone, peek in from below as in a solo dance.
                let height = min(room, size, max(minimum, top - low))
                let inset = height * Self.breadth / 2 + air
                let centre = min(right - inset, max(left + inset, preferred))
                if let best {
                    if height < best.size { continue }
                    if height == best.size, abs(centre - preferred) >= abs(best.x - preferred) { continue }
                }
                let feet = top < low + minimum ? top - minimum : low
                best = DanceSpot(x: centre, floor: feet, size: height, isInFront: true)
            }
        }
        return best ?? self
    }

    /// Next to the dancer, on the side with more room. When there's none, Mai comes closer
    /// to the phone and dances in front of their feet. A face always stays free.
    /// `roomy` keeps some distance, for someone who comes closer. `current` is where Mai
    /// stands already, and it takes a clear reason to change that.
    static func beside(_ dancer: Dancer, in frame: DanceFrame, side: Float, roomy: Bool = false, current: DanceSpot? = nil) -> DanceSpot {
        let tall = max(0.1, dancer.head.y + dancer.headSize - dancer.floor), low = frame.bottom + 0.045 * frame.height
        let room = (side > 0 ? frame.right - dancer.centre : dancer.centre - frame.left) - dancer.width / 2 - dancer.span
        var spot = DanceSpot()
        spot.size = dancer.seesFeet ? min(0.40, max(0.2, tall / frame.height * 0.48)) * frame.height : 0.34 * frame.height
        spot.size = min(spot.size, frame.width * 0.66 / breadth)
        let need: Float = current.map { $0.isInFront ? 1.2 : 0.6 } ?? 0.9
        if dancer.seesFeet, room >= spot.size * breadth * need {
            spot.floor = max(low, dancer.floor - 0.05 * spot.size)
        } else if dancer.seesFeet {
            spot.isInFront = true
            spot.size *= 1.1
            spot.floor = max(low, dancer.floor - 0.72 * spot.size)
        } else {
            spot.floor = low
        }

        func fit() {
            let half = spot.size * breadth / 2, edge = half + 0.015 * frame.width
            let near = dancer.centre + side * (dancer.width / 2 + dancer.span + half), far = side > 0 ? frame.right - edge : frame.left + edge
            spot.x = min(frame.right - edge, max(frame.left + edge, near + (far - near) * (roomy ? 0.5 : 0.2)))
            guard let fold = frame.fold, spot.x + half > fold.lowerBound, spot.x - half < fold.upperBound else { return }
            let before = fold.lowerBound - half, after = fold.upperBound + half
            let fitsBefore = before >= frame.left + half, fitsAfter = after <= frame.right - half
            spot.x = fitsBefore && (!fitsAfter || abs(before - spot.x) < abs(after - spot.x)) ? before : after
        }
        fit()
        guard spot.covers(dancer) else { return spot }
        let chin = chin(of: dancer)
        // With room to spare, or the next nod would send Mai off again.
        spot.size = max(0.14 * frame.height, min(spot.size, (chin - spot.floor) * 0.8))
        fit()
        // Someone leaning over the phone. Peek in from below.
        if spot.covers(dancer) { spot.floor = min(spot.floor, chin - spot.size * 1.2) }
        return spot
    }
}
