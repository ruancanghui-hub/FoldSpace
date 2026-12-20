import AppKit
import XCTest
@testable import FoldSpace

final class SwitchAndSetupTests: XCTestCase {
    func testTabCycleSkipsStaleItemsAndKeepsMinimizedWindowsReachable() {
        let order = SwitcherNavigation.order(visible: [4, 5, 6], minimized: [7, 8, 4],
                                             recent: [99, 6, 6, 5, 7], active: 5)
        XCTAssertEqual(order, [5, 6, 7, 4, 8])
        XCTAssertEqual(SwitcherNavigation.next(in: order, from: 5, backward: false), 6)
        XCTAssertEqual(SwitcherNavigation.next(in: order, from: 5, backward: true), 8)
        XCTAssertEqual(SwitcherNavigation.next(in: order, from: 8, backward: false), 5)
        XCTAssertEqual(SwitcherNavigation.next(in: order, from: 99, backward: false), 5)
        XCTAssertNil(SwitcherNavigation.next(in: [], from: nil, backward: false))
    }

    func testTabArrowsUseDisplayPositionsAndAlignedChips() {
        let points: [WID:CGPoint] = [1:.init(x: -500, y:400), 2:.init(x: 230, y:400),
                                      3:.init(x: 240, y:475), 4:.init(x: 640, y:385)]
        func move(_ key: UInt16) -> WID {
            SwitcherNavigation.neighbor(of: 2, key: key, order: [4, 3, 2, 1], centers: points)
        }
        XCTAssertEqual(move(123), 1)
        XCTAssertEqual(move(124), 4)
        XCTAssertEqual(move(125), 3)
        XCTAssertEqual(move(126), 2)
        XCTAssertEqual(move(48), 2)
    }

    func testMinimizedRecoveryUsesUnfilledSlotsOnly() {
        let saved = Arrangement(name:"Review", scenes:[
            .init(screen:"A", name:"A", plan:.init(), apps:[["browser"], ["mail"]]),
            .init(screen:"B", name:"B", plan:.init(), apps:[["browser", "browser"], ["music"]])
        ])
        let remaining = SetupPlan.missingSlots(saved, requested:["browser", "mail"],
                                               visible:["browser", "mail", "mail", "another"])
        XCTAssertEqual(remaining, ["browser": 2])
    }

    func testChangedStatusUsesEffectiveDisplaysAndIgnoresStackCycling() {
        let rect = CGRect(x:0,y:0,width:1920,height:1080)
        let display = Display(key:"main",name:"main",area:rect,bounds:rect,space:1)
        let plan = ScreenPlan(layout:.grid,count:3)
        let saved = Arrangement(name:"Desk",scenes:[
            .init(screen:"main", name:"main", plan:plan, apps:[["browser"], ["editor"]]),
            .init(screen:"unplugged", name:"other", plan:plan, apps:[["mail"]])
        ])
        func matches(_ apps: [[String]]) -> Bool {
            let current = Arrangement(name:"",scenes:[
                .init(screen:"main",name:"main",plan:plan,apps:apps)
            ])
            return SetupPlan.matches(saved,current:current,screens:[display],prefs:Preferences())
        }
        XCTAssertTrue(matches([["browser"], ["mail","editor"]]))
        XCTAssertFalse(matches([["browser"], ["editor"]]))
        XCTAssertFalse(matches([["editor"], ["mail","browser"]]))
        XCTAssertFalse(matches([["browser"], ["mail","editor"], ["notes"]]))
    }
}
