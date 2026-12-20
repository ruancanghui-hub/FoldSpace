import CoreGraphics
import XCTest
@testable import FoldSpace

final class UltrawideReflowTests: XCTestCase {
    private let screen = Display(
        key: "wide", name: "34-inch",
        area: CGRect(x: -3440, y: -106, width: 3440, height: 1344),
        bounds: CGRect(x: -3440, y: -130, width: 3440, height: 1440),
        space: 23
    )

    private func board(_ count: Int, limit: Int) -> Board {
        var b = Board()
        b.adjust(to: limit, float: false)
        for id in 1...count { b.add(WID(id), active: nil, preferMain: false, float: false) }
        return b
    }

    func testFiveWindowsFit3440By1440WithMenuBarAndDock() {
        var p = Preferences()
        p.plans[screen.context] = ScreenPlan(layout: .side, count: 5)
        let b = board(5, limit: screen.limit(p))
        let layout = Placement(b, geometry: screen.geometry(p), minimums: [:])
        XCTAssertEqual(layout.groups.map(\.front), [1, 2, 3, 4, 5])
        XCTAssertEqual(layout.rects.map(\.width), [1278, 1278, 852, 852, 852])
        XCTAssertTrue(layout.rects.allSatisfy(screen.area.contains))
        XCTAssertEqual(layout.rects[2].maxY + 8, layout.rects[3].minY)
        XCTAssertEqual(layout.rects[3].maxY + 8, layout.rects[4].minY)
        XCTAssertEqual(layout.rects[4].maxY, layout.rects[0].maxY)
        XCTAssertTrue(layout.floating.isEmpty)
    }

    func testClosingOtherTilesUnpacksAutomaticStacksWithoutChangingLimit() {
        var b = board(5, limit: 3)
        XCTAssertEqual(b.fronts, [1, 2, 5])
        b.remove(1)
        b.remove(2)
        b.adjust(to: 3, float: false)
        XCTAssertEqual(Set(b.fronts), [3, 4, 5])
        XCTAssertEqual(b.fronts.first, 5)
        XCTAssertTrue(b.overflow.isEmpty)
    }

    func testManualStackKeepsItsMembersWhenOverflowFindsRoom() {
        var b = board(3, limit: 3)
        b.insert(4, into: 0)
        b.add(5, active: 4, preferMain: false, float: false)
        b.remove(3)
        b.adjust(to: 3, float: false)
        XCTAssertEqual(b.stacks[0].ids, [1, 4])
        XCTAssertEqual(b.stacks[2].ids, [5])
        b.remove(2)
        b.adjust(to: 3, float: false)
        XCTAssertEqual(b.stacks[0].ids, [1, 4])
        XCTAssertEqual(b.stacks.count, 2)
    }

    func testFloatPolicyOnlyAffectsAutomaticExtrasAndRefillsFreeSpace() {
        var b = board(4, limit: 3)
        b.insert(8, into: 0)
        b.adjust(to: 3, float: true)
        XCTAssertEqual(b.waiting, [3])
        XCTAssertEqual(b.stacks[0].ids, [1, 8])
        b.remove(2)
        b.adjust(to: 3, float: false)
        XCTAssertEqual(b.fronts, [8, 4, 3])
        XCTAssertTrue(b.waiting.isEmpty)
    }

    func testHiddenAppRestoresMultipleSlotsIndependentOfZOrder() {
        var b = board(3, limit: 3)
        var slots: [WID: ReturnSlot] = [:]
        let old = Dictionary(uniqueKeysWithValues: b.ids.map { ($0, WindowFootprint(pid: 34, frame: screen.area)) })
        _ = b.reconcile(members: [], display: screen, prefs: Preferences(),
                        old: old, live: [:], current: nil, previous: 1, recent: [], suspended: &slots)
        XCTAssertEqual([slots[1]?.index, slots[2]?.index, slots[3]?.index], [0, 1, 2])
        _ = b.reconcile(members: [2, 1, 3, 3], display: screen, prefs: Preferences(),
                        old: [:], live: old, current: 1, previous: nil, recent: [], suspended: &slots)
        XCTAssertEqual(b.fronts, [1, 2, 3])
        XCTAssertEqual(b.ids.count, 3)
    }

    func testFloatingSlotDoesNotDisableRemainingDividers() {
        let geometry = screen.geometry(Preferences())
        let pair = geometry.frames(count: 2)
        let slots = [pair[0], CGRect.null, pair[1]]
        let splits = geometry.stepped(index: 2, by: 40, frames: slots)
        var p = Preferences()
        p.plans[screen.context] = ScreenPlan(splits: splits)
        XCTAssertEqual(screen.geometry(p).frames(count: 2)[1].width, pair[1].width + 40)
        XCTAssertEqual(Geometry.neighbor(of: 0, in: slots, direction: .right), 2)
        XCTAssertEqual(geometry.stepped(index: 1, by: 40, frames: slots), Splits())
    }

    func testKeyboardStopsAtLearnedMinimumAndNeverSavesAnInvisibleChange() {
        let g = screen.geometry(Preferences())
        let minima = [CGSize(width: 2000, height: 0), CGSize.zero]
        let frames = g.frames(count: 2, minimums: minima)
        XCTAssertEqual(frames[0].width, 2000)
        XCTAssertEqual(g.stepped(index: 0, by: -40, frames: frames, minimums: minima), Splits())
        XCTAssertNotEqual(g.stepped(index: 0, by: 40, frames: frames, minimums: minima), Splits())
    }

    func testScaledUltrawideStillOffersFiveSideTiles() {
        let g = Geometry(area: CGRect(x: 0, y: 24, width: 1720, height: 632), layout: .side,
                         displaySize: CGSize(width: 1720, height: 720))
        XCTAssertEqual(g.capacity, 5)
        XCTAssertEqual(g.frames(count: 5).count, 5)
        XCTAssertTrue(g.frames(count: 5).allSatisfy { $0.height >= 150 })
    }

    func testImpossibleLearnedSizesDoNotEvictSmallerWindowsAfterDisplayChange() {
        let b = board(3, limit: 3)
        let limits: [WID: CGSize] = [1: .init(width: 4000, height: 0),
                                     2: .init(width: 2600, height: 1200),
                                     3: .init(width: 0, height: 1450)]
        let plan = Placement(b, geometry: screen.geometry(Preferences()), minimums: limits)
        XCTAssertEqual(plan.floating, [1, 3])
        XCTAssertEqual(plan.groups.map(\.front), [2])
        XCTAssertEqual(plan.slots[1], plan.rects.first)
    }
}
