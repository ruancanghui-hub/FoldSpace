import CoreGraphics
import XCTest
@testable import FoldSpace

final class SetupTests: XCTestCase {
    private func display(_ id: String) -> Display {
        let rect = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        return Display(key: id, name: id, area: rect, bounds: rect, space: 1)
    }

    private func scene(_ id: String, _ apps: [[String]], _ count: Int = 3) -> Arrangement.Scene {
        .init(screen: id, name: id, plan: .init(layout: .grid, count: count), apps: apps)
    }

    func testNoScreenOrUsableWindowLeavesDesktopUntouched() {
        let saved = Arrangement(name: "Dev", scenes: [scene("main", [["editor"]])])
        let disconnected = SetupPlan(saved, screens: [], prefs: .init(), windows: [(1, "editor")])
        XCTAssertNil(disconnected.firstID)
        XCTAssertTrue(disconnected.boards.isEmpty)
        let waiting = SetupPlan(saved, screens: [display("main")], prefs: .init(), windows: [(1, "mail")])
        XCTAssertNil(waiting.firstID)
        XCTAssertTrue(waiting.plans.isEmpty)
        XCTAssertEqual(waiting.missing, ["editor"])
    }

    func testRemapSpareMonitorWithoutStealingAnotherScenesExactMatch() {
        let main = display("main"), spare = display("spare"), desk = display("desk")
        let saved = Arrangement(name: "Work", scenes: [
            scene("missing", [["chat"]], 2), scene("main", [["notes"]]), scene("desk", [["editor"]], 4)
        ])
        let plan = SetupPlan(saved, screens: [main, desk, spare], prefs: .init(),
                             windows: [(3, "editor"), (2, "notes"), (1, "chat")])
        XCTAssertEqual(plan.firstID, 2)
        XCTAssertEqual(plan.boards[main.context]?.fronts, [2])
        XCTAssertEqual(plan.boards[spare.context]?.fronts, [1])
        XCTAssertEqual(plan.plans[spare.context]?.count, 2)
        XCTAssertEqual(plan.boards[desk.context]?.fronts, [3])
        XCTAssertEqual(plan.plans[desk.context]?.count, 4)
    }

    func testMissingScreenFallsBehindLastMainTileEvenWithSpareCapacity() {
        let main = display("main")
        let saved = Arrangement(name: "Laptop", scenes: [
            scene("absent", [["chat"], ["timer", "calendar"]], 1),
            scene("main", [["notes"], ["editor", "browser"]], 4)
        ])
        let plan = SetupPlan(saved, screens: [main], prefs: .init(), windows: [
            (1, "chat"), (2, "timer"), (3, "calendar"), (4, "notes"), (5, "editor"), (6, "browser")
        ])
        XCTAssertEqual(plan.plans[main.context]?.count, 4)
        XCTAssertEqual(plan.boards[main.context]?.stacks, [Stack(4), Stack([5, 6, 1, 2, 3], front: 5)])
    }

    func testRepeatedAppUsesDistinctWindowsInOrderAndCollapsesEmptySlots() {
        let main = display("main")
        let saved = Arrangement(name: "Compare", scenes: [
            scene("main", [["browser"], ["browser", "editor"], ["browser"], ["notes"]], 4)
        ])
        let plan = SetupPlan(saved, screens: [main], prefs: .init(), windows: [
            (2, "browser"), (2, "browser"), (6, "editor"), (1, "browser")
        ])
        XCTAssertEqual(plan.boards[main.context]?.stacks, [Stack(2), Stack([1, 6], front: 1)])
        XCTAssertEqual(plan.assigned, [1, 2, 6])
        XCTAssertEqual(plan.missing, ["notes"])
    }

    func testExcludedAppsDoNotReserveScreensOrSlots() {
        let main = display("main")
        var prefs = Preferences()
        prefs.excluded.insert("player")
        let saved = Arrangement(name: "Study", scenes: [
            scene("main", [["player"]], 1), scene("original", [["player", "editor"], ["browser"]], 3)
        ])
        let plan = SetupPlan(saved, screens: [main], prefs: prefs, windows: [
            (1, "player"), (2, "browser"), (3, "editor")
        ])
        XCTAssertEqual(SetupPlan.requests(saved, excluding: prefs.excluded), ["editor", "browser"])
        XCTAssertEqual(plan.plans[main.context]?.count, 3)
        XCTAssertEqual(plan.boards[main.context]?.fronts, [3, 2])
        XCTAssertTrue(plan.missing.isEmpty)
    }
}
