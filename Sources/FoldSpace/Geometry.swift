import CoreGraphics
import Foundation

enum Layout: String, CaseIterable, Codable {
    case grid, columns, rows, side
}

enum Direction: CaseIterable {
    case left, right, up, down
}

struct Edges: Codable, Equatable {
    var top: CGFloat = 0
    var bottom: CGFloat = 0
    var left: CGFloat = 0
    var right: CGFloat = 0
}

/// Divider positions belong to slots, not to windows. Store proportions so the
/// same dividers work after a display is rescaled or its Dock moves.
struct Splits: Codable, Equatable {
    fileprivate var cuts: [String: [CGFloat]] = [:]
}

struct Geometry {
    let area: CGRect
    let layout: Layout
    let gap: CGFloat
    let edges: Edges
    let ratio: CGFloat
    let splits: Splits
    private let displaySize: CGSize

    init(area: CGRect, layout: Layout, gap: CGFloat = 8, edges: Edges = .init(),
         ratio: CGFloat = 0.5, splits: Splits = .init(), displaySize: CGSize? = nil) {
        self.area = area
        self.layout = layout
        self.gap = max(0, gap.rounded())
        self.edges = edges
        self.ratio = min(1, max(0, ratio))
        self.splits = splits
        self.displaySize = displaySize ?? area.size
    }

    // The Dock and menu bar reduce usable area, but never change monitor type.
    private var portrait: Bool { displaySize.height > displaySize.width }
    private var wideSide: Bool { layout == .side && displaySize.width >= 2 * displaySize.height }
    private var vertical: Bool { portrait || layout == .rows }
    private var bounds: CGRect {
        let x = ceil(area.minX + max(0, edges.left)) + gap
        let y = ceil(area.minY + max(0, edges.top)) + gap
        let w = floor(area.maxX - max(0, edges.right)) - gap - x
        let h = floor(area.maxY - max(0, edges.bottom)) - gap - y
        return CGRect(x: x, y: y, width: max(0, w), height: max(0, h))
    }

    /// Nominal usability thresholds for choosing the window count. Individual
    /// windows may resize below these thresholds when another app needs room.
    var capacity: Int {
        let box = bounds
        func fit(_ span: CGFloat, _ extent: CGFloat, limit: Int) -> Int {
            guard span.isFinite else { return 1 }
            return max(1, min(limit, Int((span + gap) / (extent + gap))))
        }
        switch layout {
        case .grid:
            let bands = vertical ? box.height >= 300 + gap : box.width >= 480 + gap
            let split = vertical ? box.width >= 480 + gap : box.height >= 300 + gap
            return !bands ? 1 : (split ? 4 : 2)
        case .columns where !portrait:
            return fit(box.width, 400, limit: 4)
        case .columns, .rows:
            return fit(box.height, 300, limit: 3)
        case .side where portrait:
            return box.height < 300 + gap ? 1 : 1 + fit(box.width, 220, limit: 4)
        case .side:
            guard box.width >= 480 + gap else { return 1 }
            if wideSide {
                guard box.width >= 720 + gap * 2 else { return 2 }
                // A 3440×1440 monitor can report 1720×720 points at 2×.
                // The right-hand strip is intended for small auxiliary panes.
                return 2 + fit(box.height, 180, limit: 3)
            }
            return 1 + fit(box.height, 300, limit: 3)
        }
    }

    /// Build columns of rows, transposed for tall screens. In a four-window
    /// fold the new window goes below the first one, preserving the right pair.
    private func groups(_ count: Int) -> [[Int]] {
        if count == 1 { return [[0]] }
        switch layout {
        case .grid:
            return count == 4 ? [[0, 3], [1, 2]] : [[0], Array(1..<count)]
        case .side where wideSide && count >= 3:
            return [[0], [1], Array(2..<count)]
        case .side:
            return [[0], Array(1..<count)]
        case .columns, .rows:
            return (0..<count).map { [$0] }
        }
    }

    private var name: String { layout.rawValue + (vertical ? ".v" : ".h") }

    /// Each group is a band along the main axis. Lay out all bands, then
    /// subdivide each on the other axis. All dimensions use top-left AX points.
    func frames(count: Int, minimums: [CGSize] = []) -> [CGRect] {
        guard count > 0, count <= capacity, !bounds.isEmpty else { return [] }
        let box = bounds
        let bands = groups(count)
        let floorWidth: CGFloat = portrait && layout == .side ? 220 : 240
        let sizes = (0..<count).map { i -> CGSize in
            let size = minimums.indices.contains(i) ? minimums[i] : .zero
            return CGSize(width: max(ceil(size.width), min(floorWidth, box.width)),
                          height: max(ceil(size.height), min(150, box.height)))
        }
        let major = bands.map { band in
            band.map { vertical ? sizes[$0].height : sizes[$0].width }.max() ?? 0
        }
        let length = vertical ? box.height : box.width
        let breadth = vertical ? box.width : box.height
        guard let main = partition(length, minima: major, key: name, primary: true) else { return [] }
        var result = Array(repeating: CGRect.zero, count: count)
        for (i, band) in bands.enumerated() {
            let minor = band.map { vertical ? sizes[$0].width : sizes[$0].height }
            guard let parts = partition(breadth, minima: minor, key: name + ".\(i)") else { return [] }
            for (j, index) in band.enumerated() {
                let x = vertical ? parts[j] : main[i]
                let y = vertical ? main[i] : parts[j]
                result[index] = CGRect(x: box.minX + x.start, y: box.minY + y.start,
                                       width: x.size, height: y.size)
            }
        }
        return result
    }

    private typealias Span = (start: CGFloat, size: CGFloat)

    private func partition(_ length: CGFloat, minima: [CGFloat], key: String,
                           primary: Bool = false) -> [Span]? {
        let count = minima.count
        let room = length - CGFloat(count - 1) * gap
        var reserve = minima.reduce(0, +)
        guard room >= reserve else { return nil }
        guard count > 1 else { return [(0, room)] }

        let saved = splits.cuts[key] ?? []
        let first = primary ? ratio : 1 / CGFloat(count)
        var result: [Span] = []
        var start: CGFloat = 0
        for i in minima.indices {
            reserve -= minima[i]
            let cut: CGFloat
            if i == count - 1 {
                cut = room
            } else {
                let fraction: CGFloat
                if saved.indices.contains(i) {
                    fraction = saved[i]
                } else if primary && wideSide && count == 3 {
                    // Two main panes share the left three quarters.
                    fraction = i == 0 ? first * 0.75 : 0.75
                } else {
                    fraction = first + (1 - first) * CGFloat(i) / CGFloat(count - 1)
                }
                // Reserve all downstream minima. Never overwrite the stored
                // preference when temporarily accommodating a larger app.
                cut = max(start + minima[i], min((room * fraction).rounded(), room - reserve))
            }
            result.append((start + CGFloat(i) * gap, cut - start))
            start = cut
        }
        return result
    }

    /// Ignore outside edges. Only the two band dividers and the two internal
    /// dividers adjacent to this window can change.
    func resized(index: Int, to frame: CGRect, frames slots: [CGRect], minimums: [CGSize] = []) -> Splits {
        // A floating app can leave a null entry in the board's slot map.
        // Its neighbors still have working dividers in the compact layout.
        let visible = slots.indices.filter { !slots[$0].isNull && !slots[$0].isEmpty }
        guard let index = visible.firstIndex(of:index), visible.count <= capacity,
              !frame.isEmpty, !frame.isInfinite else { return splits }
        let frames = visible.map { slots[$0] }
        let bands = groups(frames.count)
        guard let i = bands.firstIndex(where: { $0.contains(index) }),
              let j = bands[i].firstIndex(of: index) else { return splits }
        var result = splits
        func update(_ rects: [CGRect], at position: Int, vertical: Bool, key: String) {
            guard rects.count > 1 else { return }
            func leading(_ rect: CGRect) -> CGFloat { vertical ? rect.minY : rect.minX }
            func trailing(_ rect: CGRect) -> CGFloat { vertical ? rect.maxY : rect.maxX }
            let start = leading(bounds)
            let room = trailing(bounds) - start - CGFloat(rects.count - 1) * gap
            guard room > 0 else { return }
            let old = frames[index]
            let before = leading(frame) - leading(old)
            let after = trailing(frame) - trailing(old)
            guard (position > 0 && abs(before) >= 0.5)
                    || (position < rects.count - 1 && abs(after) >= 0.5) else { return }
            var cuts = splits.cuts[key] ?? []
            for n in 0..<(rects.count - 1) {
                let delta = n + 1 == position ? before : (n == position ? after : 0)
                if abs(delta) < 0.5 && cuts.indices.contains(n) { continue }
                let proposed = trailing(rects[n]) + delta - start - CGFloat(n) * gap
                let value = max(0, min(1, proposed / room))
                if cuts.indices.contains(n) { cuts[n] = value } else { cuts.append(value) }
            }
            result.cuts[key] = cuts
        }
        update(bands.map { frames[$0[0]] }, at: i, vertical: vertical, key: name)
        update(bands[i].map { frames[$0] }, at: j, vertical: !vertical, key: name + ".\(i)")
        guard result != splits else { return splits }
        let changed = Geometry(area:area, layout:layout, gap:gap, edges:edges, ratio:ratio,
                               splits:result, displaySize:displaySize)
        let limits = visible.map { minimums.indices.contains($0) ? minimums[$0] : .zero }
        let proposed = changed.frames(count:frames.count, minimums:limits)
        // An attempted step at a limit shouldn't persist a phantom divider or
        // require multiple key presses before the opposite step works.
        guard !proposed.isEmpty, proposed != frames else { return splits }
        return result
    }

    func stepped(index: Int, by amount: CGFloat, frames: [CGRect], minimums: [CGSize] = []) -> Splits {
        guard frames.indices.contains(index), !frames[index].isEmpty else { return splits }
        let old = frames[index]
        let target = old.insetBy(dx: min(-amount, (old.width - 1) / 2),
                                 dy: min(-amount, (old.height - 1) / 2))
        return resized(index: index, to: target, frames: frames, minimums:minimums)
    }

    /// Consider only overlapping faces. At an equally near split, the
    /// topmost (or leftmost) adjacent slot takes precedence.
    static func neighbor(of index: Int, in frames: [CGRect], direction: Direction) -> Int? {
        guard frames.indices.contains(index), !frames[index].isEmpty else { return nil }
        let source = frames[index]
        let horizontal = direction == .left || direction == .right
        var best: (distance: CGFloat, order: CGFloat, index: Int)?
        for (i, f) in frames.enumerated() where i != index && !f.isEmpty {
            let distance: CGFloat
            switch direction {
            case .left: distance = source.minX - f.maxX
            case .right: distance = f.minX - source.maxX
            case .up: distance = source.minY - f.maxY
            case .down: distance = f.minY - source.maxY
            }
            guard distance >= -0.5 else { continue }
            let overlap = horizontal
                ? min(source.maxY, f.maxY) - max(source.minY, f.minY)
                : min(source.maxX, f.maxX) - max(source.minX, f.minX)
            guard overlap > 0 else { continue }
            let candidate = (distance, horizontal ? f.minY : f.minX, i)
            if let current = best, current <= candidate { continue }
            best = candidate
        }
        return best?.index
    }
}
