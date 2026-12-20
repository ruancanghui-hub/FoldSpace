import CoreGraphics
import XCTest
@testable import FoldSpace

final class GeometryTests: XCTestCase {
    private let laptop = CGRect(x: 0, y: 24, width: 1470, height: 820)
    private let large = CGRect(x: -1920, y: -80, width: 1920, height: 1080)
    private let wide = CGRect(x: 320, y: -1440, width: 3440, height: 1440)
    private let tall = CGRect(x: 1470, y: 0, width: 1080, height: 1920)

    func testVisibleAreaReservedBarsAndFoldOrder() {
        let edges = Edges(top: 10, bottom: 30, left: 22, right: 12)
        let g = Geometry(area: laptop, layout: .grid, gap: 8, edges: edges)
        XCTAssertEqual(g.frames(count: 1), [CGRect(x: 30, y: 42, width: 1420, height: 764)])
        let two = g.frames(count: 2)
        let three = g.frames(count: 3)
        let four = g.frames(count: 4)
        XCTAssertEqual(two[0], three[0])
        XCTAssertEqual(two[1], three[1].union(three[2]))
        XCTAssertEqual(four[1], three[1])
        XCTAssertEqual(four[2], three[2])
        XCTAssertEqual(four[0].union(four[3]), two[0])
        XCTAssertEqual(four[0].maxY + 8, four[3].minY)
        XCTAssertEqual(four[3].maxX + 8, four[2].minX)
    }

    func testCapacityMatchesMonitorShapes() {
        XCTAssertEqual(Layout.allCases.map { Geometry(area: laptop, layout: $0).capacity }, [4, 3, 2, 3])
        XCTAssertEqual(Layout.allCases.map { Geometry(area: large, layout: $0).capacity }, [4, 4, 3, 4])
        XCTAssertEqual(Layout.allCases.map { Geometry(area: wide, layout: $0).capacity }, [4, 4, 3, 5])
        XCTAssertEqual(Layout.allCases.map { Geometry(area: tall, layout: $0).capacity }, [4, 3, 3, 5])
    }

    func testPortraitAndUltrawideSpecialCases() {
        let grid = Geometry(area: tall, layout: .grid, gap: 0, ratio: 0.6).frames(count: 3)
        XCTAssertEqual(grid[0], CGRect(x: 1470, y: 0, width: 1080, height: 1152))
        XCTAssertEqual(grid[1].minY, grid[0].maxY)
        XCTAssertEqual(grid[1].maxX, grid[2].minX)
        let side = Geometry(area: tall, layout: .side, gap: 0).frames(count: 5)
        XCTAssertEqual(side[0].width, 1080)
        XCTAssertTrue(side.dropFirst().allSatisfy { $0.width == 270 && $0.minY == 960 })
        XCTAssertEqual(Geometry(area: tall, layout: .columns).frames(count: 3),
                       Geometry(area: tall, layout: .rows).frames(count: 3))
        let u = Geometry(area: wide, layout: .side, gap: 0).frames(count: 5)
        XCTAssertEqual(u[0].size, CGSize(width: 1290, height: 1440))
        XCTAssertEqual(u[1].size, u[0].size)
        XCTAssertTrue(u.dropFirst(2).allSatisfy { $0.width == 860 && $0.height == 480 })
    }

    func testDockDoesNotTurnARegularMonitorIntoAnUltrawide() {
        let visible = CGRect(x: 0, y: 24, width: 1920, height: 950)
        let g = Geometry(area: visible, layout: .side, displaySize: large.size)
        XCTAssertEqual(g.capacity, 4)
        let frames = g.frames(count: 3)
        XCTAssertEqual(frames[1].minX, frames[2].minX)
        XCTAssertLessThan(frames[1].height, frames[0].height)
    }

    func testMainShareAndMinimumSizeNegotiation() {
        let cols = Geometry(area: large, layout: .columns, gap: 0, ratio: 0.6)
        XCTAssertEqual(cols.frames(count: 3).map(\.width), [1152, 384, 384])
        XCTAssertEqual(Geometry(area: large, layout: .rows, gap: 0, ratio: 2 / 3)
            .frames(count: 3).map(\.height), [720, 180, 180])
        let big = CGSize(width: 952, height: 732)
        let g = Geometry(area: laptop, layout: .grid)
        let original = g.frames(count: 3)
        XCTAssertEqual(g.frames(count: 3, minimums: [big])[0].width, 952)
        XCTAssertTrue(g.frames(count: 3, minimums: [.zero, .zero, big]).isEmpty)
        XCTAssertTrue(g.frames(count: 2, minimums: [big, big]).isEmpty)
        XCTAssertEqual(g.frames(count: 3), original)
    }

    func testResizingSharesOnlyInternalEdgesAndSurvivesWindowCountChanges() throws {
        let g = Geometry(area: large, layout: .grid)
        let f = g.frames(count: 3)
        var outside = f[0]
        outside.origin.x += 50
        outside.size.width -= 50
        XCTAssertEqual(g.resized(index: 0, to: outside, frames: f), Splits())
        var target = f[1]
        target.origin.x -= 120
        target.size.width += 120
        target.size.height -= 90
        let splits = g.resized(index: 1, to: target, frames: f)
        let stored = try JSONDecoder().decode(Splits.self, from: JSONEncoder().encode(splits))
        let changed = Geometry(area: large, layout: .grid, ratio: 0.6, splits: stored)
        XCTAssertEqual(changed.frames(count: 3)[1], target)
        XCTAssertEqual(changed.frames(count: 2)[0].width, f[0].width - 120)
        XCTAssertEqual(changed.frames(count: 4)[1], target)
        let forced = changed.frames(count: 3, minimums: [CGSize(width: 1100, height: 0)])
        XCTAssertEqual(forced[0].width, 1100)
        XCTAssertEqual(changed.frames(count: 3)[1], target)
    }

    func testKeyboardGrowthOnBothSidesOfMiddleRow() {
        let g = Geometry(area: large, layout: .rows)
        let f = g.frames(count: 3)
        let splits = g.stepped(index: 1, by: 30, frames: f)
        let after = Geometry(area: large, layout: .rows, splits: splits).frames(count: 3)
        XCTAssertEqual(after[0].height, f[0].height - 30)
        XCTAssertEqual(after[1].height, f[1].height + 60)
        XCTAssertEqual(after[2].height, f[2].height - 30)
    }

    func testDirectionalNeighborPrefersTopOfStackAndSkipsDiagonals() {
        let side = Geometry(area: large, layout: .side).frames(count: 4)
        XCTAssertEqual(Geometry.neighbor(of: 0, in: side, direction: .right), 1)
        XCTAssertEqual(Geometry.neighbor(of: 2, in: side, direction: .left), 0)
        XCTAssertEqual(Geometry.neighbor(of: 2, in: side, direction: .up), 1)
        XCTAssertEqual(Geometry.neighbor(of: 2, in: side, direction: .down), 3)
        XCTAssertNil(Geometry.neighbor(of: 0, in: side, direction: .down))
        XCTAssertNil(Geometry.neighbor(of: 1, in: side, direction: .right))
    }

    func testFramesStayOnScreenAndSeparateAtEveryCapacityAndResizeExtreme() {
        let shapes = [laptop, large, wide, tall, CGRect(x: 0, y: 0, width: 800, height: 400)]
        for box in shapes {
            for layout in Layout.allCases {
                for gap: CGFloat in [0, 8, 24] {
                    let g = Geometry(area: box, layout: layout, gap: gap, ratio: 2 / 3)
                    XCTAssertTrue(g.frames(count: 0).isEmpty)
                    XCTAssertTrue(g.frames(count: g.capacity + 1).isEmpty)
                    for count in 1...g.capacity {
                        let f = g.frames(count: count)
                        XCTAssertEqual(f.count, count)
                        for index in f.indices {
                            for delta: CGFloat in [-1000, 0, 1000] {
                                let splits = g.stepped(index: index, by: delta, frames: f)
                                let changed = Geometry(area: box, layout: layout, gap: gap,
                                                       ratio: 2 / 3, splits: splits).frames(count: count)
                                XCTAssertEqual(changed.count, count)
                                for (i, a) in changed.enumerated() {
                                    XCTAssertFalse(a.isEmpty)
                                    XCTAssertTrue(box.insetBy(dx: gap, dy: gap).contains(a))
                                    for b in changed.prefix(i) {
                                        XCTAssertTrue(a.maxX + gap <= b.minX || b.maxX + gap <= a.minX ||
                                                      a.maxY + gap <= b.minY || b.maxY + gap <= a.minY)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
