import CoreGraphics
import Foundation

/// Pure Tile All geometry, in Accessibility coordinates (top left, y increases down).
enum AdaptiveLayout {
    struct Item {
        let id: CGWindowID
        let frame: CGRect
        var minimum: CGSize

        init(id: CGWindowID, frame: CGRect, minimum: CGSize = .zero) {
            self.id = id
            self.frame = frame
            self.minimum = minimum
        }
    }

    // Leave room for a toolbar and content even if the app accepts a smaller size.
    static let floorSize = CGSize(width: 360, height: 240)

    static func plan(_ items: [Item], in bounds: CGRect) -> [CGWindowID: CGRect]? {
        guard !items.isEmpty else { return [:] }
        guard !bounds.isEmpty, !bounds.isInfinite, bounds.minX.isFinite, bounds.minY.isFinite,
              bounds.maxX.isFinite, bounds.maxY.isFinite,
              Set(items.map(\.id)).count == items.count,
              items.allSatisfy({ $0.frame.midX.isFinite && $0.frame.midY.isFinite &&
                  $0.minimum.width.isFinite && $0.minimum.height.isFinite }) else { return nil }

        let area = CGRect(x: ceil(bounds.minX), y: ceil(bounds.minY),
                          width: floor(bounds.maxX) - ceil(bounds.minX),
                          height: floor(bounds.maxY) - ceil(bounds.minY))
        guard area.width >= floorSize.width, area.height >= floorSize.height,
              CGFloat(items.count) * floorSize.width * floorSize.height <= area.width * area.height
        else { return nil }

        let windows = items.map { item -> Item in
            var window = item
            window.minimum = CGSize(width: max(ceil(item.minimum.width), floorSize.width),
                                    height: max(ceil(item.minimum.height), floorSize.height))
            return window
        }
        let landscape = area.width >= area.height
        var best: [CGWindowID: CGRect]?
        var bestCost = CGFloat.infinity
        let gaps: [CGFloat] = items.count == 1 ? [0] : [8, 6, 4]

        // Try both rows and columns. Each group gets n / groups windows
        // or one more, so a partial last group has no wasted cells.
        for columns in [false, true] {
            let ordered = windows.sorted { precedes($0, $1, across: columns) }
            let extent = columns ? area.width : area.height
            let minimum = columns ? floorSize.width : floorSize.height
            for count in 1...windows.count {
                if CGFloat(count) * minimum > extent { break }
                let smaller = windows.count / count
                let remainder = windows.count % count
                let sizes = (0..<count).map { smaller + ($0 >= count - remainder ? 1 : 0) }
                // Mirroring can fit a constrained window in the larger slot.
                for pattern in remainder == 0 ? [sizes] : [sizes, Array(sizes.reversed())] {
                    var start = 0
                    let groups = pattern.map { size -> [Item] in
                        defer { start += size }
                        return ordered[start..<(start + size)].sorted { precedes($0, $1, across: !columns) }
                    }
                    for gap in gaps {
                        guard let slots = arrange(groups, columns: columns, area: area, gap: gap) else { continue }
                        let sideBySide = columns ? count == 2 : count == 1
                        if windows.count == 2 && sideBySide == landscape {
                            return Dictionary(uniqueKeysWithValues: zip(groups.joined().map(\.id), slots))
                        }
                        let cost = qualityCost(slots, landscape: landscape) + (8 - gap) * 0.03
                        if cost < bestCost - 0.000001 {
                            bestCost = cost
                            best = Dictionary(uniqueKeysWithValues: zip(groups.joined().map(\.id), slots))
                        }
                        break // Use the widest gutter that fits this pattern.
                    }
                }
            }
        }
        return best
    }

    private static func precedes(_ a: Item, _ b: Item, across: Bool) -> Bool {
        if across { return (a.frame.midX, a.frame.midY, a.id) < (b.frame.midX, b.frame.midY, b.id) }
        return (a.frame.midY, a.frame.midX, a.id) < (b.frame.midY, b.frame.midX, b.id)
    }

    /// Favor comfortable proportions. Penalize the most distorted pane
    /// and large differences in area. Input ratios may reflect old tilings.
    private static func qualityCost(_ slots: [CGRect], landscape: Bool) -> CGFloat {
        let ideal: CGFloat = landscape ? 1.22 : 0.95
        let errors = slots.map { rect -> CGFloat in
            let distance = log((rect.width / rect.height) / ideal)
            return distance * distance
        }
        let areas = slots.map { $0.width * $0.height }
        return errors.reduce(0, +) / CGFloat(slots.count) + 0.35 * errors.max()!
            + 0.32 * log(areas.max()! / areas.min()!)
    }

    private static func arrange(_ groups: [[Item]], columns: Bool, area: CGRect, gap: CGFloat) -> [CGRect]? {
        let minima = groups.map { group in
            group.map { columns ? $0.minimum.width : $0.minimum.height }.max()!
        }
        let outer = columns ? area.width : area.height
        let inner = columns ? area.height : area.width
        guard var lengths = split(outer, minima: minima, gap: gap) else { return nil }

        // Give the single pane a bit more space than the pair beside it.
        if groups.count == 2 && groups[0].count + groups[1].count == 3 {
            let share: CGFloat = groups[0].count == 1 ? 0.54 : 0.46
            let space = lengths[0] + lengths[1]
            lengths[0] = max(minima[0], min(space - minima[1], (space * share).rounded()))
            lengths[1] = space - lengths[0]
        }

        var result: [CGRect] = []
        var offset = gap
        for (group, length) in zip(groups, lengths) {
            let limits = group.map { columns ? $0.minimum.height : $0.minimum.width }
            guard let widths = split(inner, minima: limits, gap: gap) else { return nil }
            var cross = gap
            for width in widths {
                let slot = CGRect(x: area.minX + (columns ? offset : cross),
                                  y: area.minY + (columns ? cross : offset),
                                  width: columns ? length : width, height: columns ? width : length)
                result.append(slot)
                cross += width + gap
            }
            offset += length + gap
        }
        return result
    }

    /// Reserve larger minimums first. Share the rest evenly in whole points.
    private static func split(_ extent: CGFloat, minima: [CGFloat], gap: CGFloat) -> [CGFloat]? {
        var remaining = extent - CGFloat(minima.count + 1) * gap
        guard minima.reduce(0, +) <= remaining else { return nil }
        var lengths = minima
        let indices = minima.indices.sorted { minima[$0] > minima[$1] }
        for (i, index) in indices.enumerated() {
            lengths[index] = max(minima[index], floor(remaining / CGFloat(indices.count - i)))
            remaining -= lengths[index]
        }
        return lengths
    }
}
