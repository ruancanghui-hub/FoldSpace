import XCTest
@testable import FoldSpace

final class ReflowTests: XCTestCase {
    let screen = Display(key:"external",name:"Studio",area:CGRect(x:0,y:24,width:1440,height:800),
                         bounds:CGRect(x:0,y:0,width:1440,height:900),space:3)
    var prefs = Preferences()
    var saved: [WID:ReturnSlot] = [:]
    var board = Board()
    var prior: [WID:WindowFootprint] = [:]
    var front: WID?

    @discardableResult
    func scan(_ order:[WID], _ active:WID?, process:[WID:pid_t] = [:]) -> [WID:WID] {
        let info = order.map { id in (id,WindowFootprint(pid:process[id] ?? pid_t(id),frame:screen.area)) }
        let now = Dictionary(uniqueKeysWithValues:info)
        let changes = board.reconcile(members:order,display:screen,prefs:prefs,old:prior,live:now,
                                      current:active,previous:front,recent:order.reversed(),suspended:&saved)
        prior = now
        front = active
        return changes
    }
    func testMinimizingAndReturningToSameStackKeepsOtherTiles() {
        scan([1,2,3],1)
        scan([1,2,3,4],4)
        XCTAssertEqual(board.fronts,[4,2,3])
        scan([1,2,3],2)
        XCTAssertEqual(board.fronts,[1,2,3])
        scan([3,2,1,4],4)
        XCTAssertEqual(board.fronts,[4,2,3])
        XCTAssertEqual(board.stacks[0].visibleFirst,[4,1])
        XCTAssertTrue(saved.isEmpty)
    }
    func testNativeTabTakesOriginalSlotButDifferentAppDoesNot() {
        scan([1,2,3],1)
        let replaced = scan([2,3,9],9,process:[9:1])
        XCTAssertEqual(replaced,[1:9])
        XCTAssertEqual(board.fronts,[9,2,3])
        XCTAssertTrue(saved.isEmpty)
        XCTAssertTrue(scan([2,3,8],8).isEmpty)
        XCTAssertEqual(board.fronts,[2,3,8])
    }
    func testPresentationSeparatesNewWindowAndPreservesUnderlyingStacks() {
        scan([1,2,3],1)
        scan([1,2,3,4],4)
        let presented = board.presenting([4,1])
        XCTAssertEqual(presented.fronts,[4,1])
        XCTAssertEqual(board.fronts,[4,2,3])
        XCTAssertTrue(board.presenting([]).stacks.isEmpty)
    }
    func testOnlyImpossibleStackMemberFloats() {
        scan([1,2,3],1)
        scan([1,2,3,4],4)
        let plan = Placement(board,geometry:screen.geometry(prefs),minimums:[4:CGSize(width:1700,height:400)])
        XCTAssertEqual(plan.floating,[4])
        XCTAssertEqual(plan.groups.map(\.front),[1,2,3])
        XCTAssertEqual(plan.rects,screen.geometry(prefs).frames(count:3))
        XCTAssertEqual(board.fronts,[4,2,3])
    }
    func testIncompatibleMinimumLeavesSlotMapUsableAfterClose() {
        scan([1,2,3],3)
        let plan = Placement(board,geometry:screen.geometry(prefs),minimums:[2:CGSize(width:300,height:780)])
        XCTAssertEqual(plan.floating,[2])
        XCTAssertTrue(plan.slots[1].isNull)
        XCTAssertEqual(plan.slots[2],plan.rects[1])
        scan([1,2],2)
        let changed = Placement(board,geometry:screen.geometry(prefs),minimums:[2:CGSize(width:300,height:780)])
        XCTAssertEqual(changed.floating,[])
        XCTAssertEqual(changed.groups.map(\.front),[1,2])
    }
    func testDragRecoveryAllowsTheNormalMouseUpCallbackToFinish() {
        var drag = DragSession(id:1,initial:screen.area,screen:screen,origin:.zero)
        drag.lastEvent = 5
        XCTAssertFalse(drag.canRecover(now:5.075))
        XCTAssertTrue(drag.canRecover(now:5.3))
    }

    func testLongAlternatingChangesNeverDuplicateOrLoseWindows() {
        for i in 1...250 {
            prefs.count = (i % 4) + 1
            prefs.newMain = i % 5 == 0
            prefs.overflowFloat = i % 7 == 0
            let ids = (1...12).map { WID($0) }.filter { (Int($0) * 17 + 7 * i) % 13 < (i % 13) }
            scan(ids, ids.last)
            XCTAssertEqual(Set(board.ids),Set(ids))
            XCTAssertEqual(board.ids.count,ids.count)
            XCTAssertLessThanOrEqual(board.stacks.count,screen.limit(prefs))
            XCTAssertTrue(board.stacks.allSatisfy { $0.ids.contains($0.front) })
        }
    }
}
