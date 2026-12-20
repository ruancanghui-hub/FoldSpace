import CoreGraphics
import XCTest
@testable import FoldSpace

final class BoardTests: XCTestCase {
    private func filled(_ limit: Int) -> Board {
        var board = Board()
        board.adjust(to: limit, float: false)
        for id in 1...limit {
            board.add(WID(id), active: nil, preferMain: false, float: false)
        }
        return board
    }

    func testOverflowJoinsFocusedStackAndCloseRestoresItsMostRecentMember() {
        var board = filled(3)
        board.add(4, active: 1, preferMain: false, float: false)
        board.add(5, active: 4, preferMain: false, float: false)
        XCTAssertEqual(board.fronts, [5, 2, 3])
        XCTAssertEqual(board.stacks[0].visibleFirst, [5, 1, 4])
        board.remove(5, mru: [5, 2, 4, 1])
        XCTAssertEqual(board.fronts, [4, 2, 3])
        board.remove(1)
        XCTAssertEqual(board.stacks, [Stack(4), Stack(2), Stack(3)])
        board.remove(4)
        XCTAssertEqual(board.fronts, [2, 3])
        board.add(6, active: 2, preferMain: false, float: false)
        XCTAssertEqual(board.fronts, [2, 3, 6])
    }

    func testFocusChangesDoNotShuffleCycleOrDropTabReplacements() {
        var stack = Stack([11, 12, 13], front: 12)
        XCTAssertEqual(stack.visibleFirst, [12, 13, 11])
        stack.front = 13
        XCTAssertEqual(stack.visibleFirst, [13, 11, 12])
        stack.replace(11, with: 21)
        XCTAssertEqual(stack.front, 13)
        stack.replace(13, with: 23)
        XCTAssertEqual(stack.front, 23)
        XCTAssertEqual(stack.ids, [21, 12, 23])
    }

    func testManualStacksSurviveRefreshEvenWithSpareTilesAndOnlyFrontWindowsSwap() {
        var board = filled(4)
        board.remove(4)
        board.insert(4, into: 0)
        board.remove(3)
        board.insert(3, into: 1, show: false)
        board.adjust(to: 4, float: false)
        XCTAssertEqual(board.fronts, [4, 2])
        board.swap(4, 2)
        XCTAssertEqual(board.stacks, [Stack([1, 2], front: 2), Stack([4, 3], front: 4)])
        let before = board
        board.swap(2, 1)
        board.swap(1, 99)
        XCTAssertEqual(board, before)
    }

    func testLowerAndRaiseCountRestoresEveryTileInOrder() {
        var board = filled(4)
        board.adjust(to: 2, float: false)
        XCTAssertEqual(board.stacks, [Stack(1), Stack([2, 3, 4], front: 2)])
        board.adjust(to: 0, float: false)
        XCTAssertEqual(board.limit, 1)
        XCTAssertEqual(board.fronts, [1])
        board.adjust(to: 4, float: false)
        XCTAssertEqual(board, filled(4))
    }

    func testFloatOverflowRefillsInOrderAndForgetsClosedWaiters() {
        var board = filled(2)
        for id in 3...5 { board.add(WID(id), active: 1, preferMain: false, float: true) }
        XCTAssertEqual(board.waiting, [3, 4, 5])
        XCTAssertNil(board.index(3))
        board.remove(4)
        board.remove(1)
        board.adjust(to: 2, float: true)
        XCTAssertEqual(board.fronts, [2, 3])
        XCTAssertEqual(board.waiting, [5])
        board.adjust(to: 2, float: false)
        XCTAssertEqual(board.stacks, [Stack(2), Stack([3, 5], front: 3)])
        XCTAssertTrue(board.waiting.isEmpty)
    }

    func testNewMainMovesLastWindowBehindOrIntoFloatQueue() {
        var stacked = filled(3)
        var floating = stacked
        stacked.add(4, active: 2, preferMain: true, float: false)
        floating.add(4, active: 2, preferMain: true, float: true)
        XCTAssertEqual(stacked.fronts, [4, 1, 2])
        XCTAssertEqual(stacked.stacks.last?.visibleFirst, [2, 3])
        XCTAssertEqual(floating.fronts, stacked.fronts)
        XCTAssertEqual(floating.waiting, [3])
        floating.adjust(to: 1, float: true)
        XCTAssertEqual(floating.waiting, [1, 2, 3])
        floating.adjust(to: 4, float: true)
        XCTAssertEqual(floating.fronts, [4, 1, 2, 3])
        XCTAssertTrue(floating.waiting.isEmpty)
    }
}

final class DisplayPlanTests: XCTestCase {
    private let bounds = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    private let area = CGRect(x: 0, y: 30, width: 1920, height: 950)

    func testSpaceAndOrientationKeepIndependentOverrides() {
        let current = Display(key: "D", name: "A", area: area, bounds: bounds, space: 41)
        let sibling = Display(key: "D", name: "A", area: area, bounds: bounds, space: 42)
        let tall = CGRect(x: 0, y: 0, width: 1080, height: 1920)
        let rotated = Display(key: "D", name: "A", area: tall, bounds: tall, space: 41)
        var prefs = Preferences()
        prefs.layout = .columns
        prefs.plans[current.context] = ScreenPlan(layout: .side, count: 5)
        XCTAssertEqual(current.plan(prefs).layout, .side)
        // The Dock can shrink the visible height without changing monitor type.
        XCTAssertEqual(current.limit(prefs), 4)
        XCTAssertEqual(sibling.plan(prefs).layout, .columns)
        XCTAssertEqual(sibling.limit(prefs), 3)
        XCTAssertEqual(rotated.plan(prefs).layout, .rows)
        prefs.plans[rotated.context] = ScreenPlan(layout: .side, count: 5)
        XCTAssertEqual(rotated.limit(prefs), 5)
        XCTAssertEqual(current.plan(prefs).layout, .side)
    }

    func testWindowOwnershipUsesMaximumOverlapOnDisplaysWithNegativeOrigins() {
        let left = CGRect(x: -1440, y: -120, width: 1440, height: 900)
        let displays = [
            Display(key: "A", name: "Primary", area: area, bounds: bounds, space: 1),
            Display(key: "B", name: "Left", area: left, bounds: left, space: 1)
        ]
        XCTAssertEqual(displays.containing(CGRect(x: -450, y: 10, width: 600, height: 500))?.key, "B")
        XCTAssertEqual(displays.containing(CGRect(x: -50, y: 10, width: 600, height: 500))?.key, "A")
        XCTAssertEqual(displays.at(CGPoint(x: -12, y: -10))?.key, "B")
        XCTAssertNil(displays.at(CGPoint(x: -12, y: 1000)))
    }

    func testScreenEdgesAndBorderRoomUseEffectivePreferences() {
        let screen = Display(key: "A", name: "Main", area: area, bounds: bounds, space: 1)
        var prefs = Preferences()
        prefs.edges = ["all": Edges(top: 16), "A": Edges(left: 80)]
        prefs.gap = 0
        prefs.thickness = 5
        prefs.style = 1
        XCTAssertEqual(prefs.effectiveGap, 5)
        XCTAssertEqual(screen.geometry(prefs).frames(count: 1).first?.origin, CGPoint(x: 85, y: 35))
        prefs.sameEdges = true
        XCTAssertEqual(screen.geometry(prefs).frames(count: 1).first?.origin, CGPoint(x: 5, y: 51))
        prefs.style = 0
        XCTAssertEqual(prefs.effectiveGap, 0)
        XCTAssertEqual(screen.geometry(prefs).frames(count: 1).first?.origin, CGPoint(x: 0, y: 46))
    }

    func testPreferencesRoundTripPreservesDividersAndAppOnlySetups() throws {
        // Exercise the persisted representation without changing any user's defaults.
        var prefs = Preferences()
        let screen = Display(key: "A", name: "Main", area: area, bounds: bounds, space: 42)
        let geometry = screen.geometry(prefs)
        let before = geometry.frames(count: 3)
        var plan = screen.plan(prefs)
        plan.splits = geometry.stepped(index: 0, by: 48, frames: before)
        prefs.plans[screen.context] = plan
        prefs.rules = [FloatRule(bundle: "com.example.tools", prefix: "Push Changes")]
        prefs.learned = ["com.example.editor": CGSize(width: 540, height: 210)]
        prefs.neverLearn = ["com.example.video"]
        let apps = [["com.example.editor", "com.example.tools"], ["com.example.editor"]]
        prefs.setups = [Arrangement(name: "Writing", scenes: [
            .init(screen: screen.key, name: screen.name, plan: plan, apps: apps)
        ])]
        let restored = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(prefs))
        XCTAssertEqual(restored, prefs)
        XCTAssertEqual(restored.setups[0].bundles, ["com.example.editor", "com.example.tools"])
        XCTAssertEqual(restored.setups[0].scenes[0].apps, apps)
        XCTAssertTrue(restored.rules[0].matches("  Push Changes to project"))
        XCTAssertFalse(restored.rules[0].matches("New Push Changes"))
        XCTAssertFalse(FloatRule(bundle: "app", prefix: "").matches("Editor"))
        let after = screen.geometry(restored).frames(count: 3)
        XCTAssertEqual(after[0].width - before[0].width, 48)
    }
}
