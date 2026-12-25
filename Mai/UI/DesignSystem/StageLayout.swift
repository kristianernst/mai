import SwiftUI

/// The usable window can be offset by the status area, narrower in Split View,
/// or shortened by the keyboard. A division is already in this view's coordinates.
struct StageLayout {
    enum Mode { case single, spread, book, tabletop, portrait, landscape }
    let mode: Mode
    let primary: CGSize
    let secondary: CGSize
    let gap: CGFloat

    var split: Bool { mode != .single }
    var stacked: Bool { mode == .tabletop || mode == .portrait }
    var fitsLowerSidebar: Bool { stacked && secondary.width >= 610 && secondary.height >= 260 }
    // Only a real horizontal fold has a surface for the reflection. Allow
    // enough room for the whole sidebar alongside the player.
    let hasVisualizer: Bool
    var replacesArt: Bool { mode == .single || mode == .landscape }
    var controlsWithArt: Bool { mode == .spread }
    var isShort: Bool { mode == .landscape || secondary.height < 370 }

    // Dismissing a panel on the cover restores the artwork. At the fold
    // it restores the visualizer, leaving the other layouts unchanged.
    func activePanel(_ selection: PlayerPanel?) -> PlayerPanel? {
        replacesArt || hasVisualizer ? selection : (selection ?? .queue)
    }

    func selecting(_ item: PlayerPanel, from current: PlayerPanel?) -> PlayerPanel? {
        (replacesArt || hasVisualizer) && current == item ? nil : item
    }

    init(_ geometry: GeometryProxy, canRender: () -> Bool) {
        var division: CGRect?
        #if compiler(>=6.4)
        if #available(iOS 27.1, *) {
            division = geometry.reservedRegions(kind: .division).first(where: \.isActive)?.frame
        }
        #endif
        self.init(size: geometry.size, division: division, canRender: canRender)
    }

    init(size: CGSize, division: CGRect? = nil, canRender: () -> Bool = { true }) {
        let w = size.width, h = size.height
        let band = (division ?? .null).intersection(CGRect(origin: .zero, size: size))
        // A partial window or the keyboard can leave only one usable side.
        if !band.isEmpty, band.width > band.height, band.minY >= 200, h - band.maxY >= 240 {
            mode = .tabletop
            primary = CGSize(width: w, height: band.minY)
            secondary = CGSize(width: w, height: h - band.maxY)
            gap = band.height
        } else if !band.isEmpty, band.height > band.width, band.minX >= 260, w - band.maxX >= 260 {
            mode = .book
            primary = CGSize(width: band.minX, height: h)
            secondary = CGSize(width: w - band.maxX, height: h)
            gap = band.width
        } else if w >= 610, h > w, h >= 760 {
            // Keep the controls in the same position as the hinge opens flat.
            mode = .portrait
            let deck = min(440, h * 0.5)
            primary = CGSize(width: w, height: h - deck)
            secondary = CGSize(width: w, height: deck)
            gap = 0
        } else if w >= 610 || (w >= 520 && h < 455) {
            mode = h < 455 ? .landscape : .spread
            let leading = min(w * 0.5, w - 290)
            primary = CGSize(width: leading, height: h)
            secondary = CGSize(width: w - leading, height: h)
            gap = 0
        } else {
            mode = .single
            primary = .zero
            secondary = size
            gap = 0
        }
        // Lazy so a phone that never folds doesn't compile the Metal scene.
        hasVisualizer = mode == .tabletop && secondary.width >= 610 && secondary.height >= 300 && canRender()
    }

    /// Only reclaim a side inset when the system reports that the corner is
    /// occupied and the entire lower part of the display is available.
    func coverInsets(in full: GeometryProxy, safe: EdgeInsets) -> EdgeInsets {
        #if compiler(>=6.4)
        if #available(iOS 27.1, *), mode == .single, safe.leading + safe.trailing > 0 {
            let regions = full.reservedRegions(kind: .occlusion).filter(\.isActive)
            if !regions.isEmpty, regions.allSatisfy({ $0.frame.maxY <= full.size.height * 0.33 }) {
                return EdgeInsets(top: 0, leading: -safe.leading, bottom: 0, trailing: -safe.trailing)
            }
        }
        #endif
        return EdgeInsets()
    }
}
