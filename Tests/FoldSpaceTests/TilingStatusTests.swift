import XCTest
@testable import FoldSpace

final class TilingStatusTests:XCTestCase {
    func testSwitchStartsTilingEvenWhenOldWelcomeWasDismissed() {
        for ready in [true,false] {
            XCTAssertEqual(TilingIntent.resolve(enable:false,trusted:true,ready:ready),.disable)
            XCTAssertEqual(TilingIntent.resolve(enable:true,trusted:false,ready:ready),.needsPermission)
        }
        XCTAssertEqual(TilingIntent.resolve(enable:true,trusted:true,ready:false),.begin)
        XCTAssertEqual(TilingIntent.resolve(enable:true,trusted:true,ready:true),.resume)
    }

    func testNeverSaysAlreadyArrangedWhenNothingWasPlaced() {
        XCTAssertEqual(TilingReport().state,.none)
        XCTAssertEqual(TilingReport(failedReads:1).state,.unreadable)
        XCTAssertEqual(TilingReport(serverUnavailable:true).state,.unavailable)
        XCTAssertEqual(TilingReport(denied:true).state,.permission)
        XCTAssertEqual(TilingReport(matched:2).state,.fixed)
        XCTAssertEqual(TilingReport(matched:2,eligible:2).state,.excluded)
        XCTAssertEqual(TilingReport(matched:2,eligible:2,included:2,rejected:1).state,.rejected)
        XCTAssertEqual(TilingReport(matched:2,eligible:2,included:2,tooLarge:1).state,.constrained)
        XCTAssertEqual(TilingReport(matched:2,eligible:2,included:2,cells:2,aligned:2).state,.ready)
    }

    func testQuickSplitSeparatesTwoFrontMostMembersOfOneStack() {
        var b = Board.paired(frontToBack:[7,7,4,8,19,12],floatingOverflow:false)
        XCTAssertEqual(b.fronts,[7,4])
        XCTAssertEqual(b.ids,[7,4,8,19,12])
        XCTAssertEqual(b.overflow,[8,19,12])
        b.remove(7)
        b.adjust(to:2,float:false)
        XCTAssertEqual(b.stacks.count,2)
        let withFloats = Board.paired(frontToBack:[2,8,9,11],floatingOverflow:true)
        XCTAssertEqual(withFloats.fronts,[2,8])
        XCTAssertEqual(withFloats.waiting,[9,11])
    }

    let initial: [WID:CGRect] = [53:CGRect(x:50,y:90,width:360,height:246),
                                71:CGRect(x:75,y:110,width:360,height:246)]

    func testVerificationRejectsMissingUnmovedStaleAndWrongWindows() throws {
        let area = CGRect(x:0,y:28,width:1440,height:833)
        let display = Display(key:"test",name:"Mac",area:area,bounds:area,space:1)
        let p = try XCTUnwrap(ProbeTargets(original:initial,screen:display))
        XCTAssertFalse(p.passed([:]))
        XCTAssertFalse(p.passed(initial))
        XCTAssertFalse(p.passed([53:p.frames[53]!,71:initial[71]!]))
        XCTAssertFalse(p.passed([53:p.frames[53]!,72:p.frames[71]!]))
        XCTAssertFalse(p.passed([53:p.frames[53]!,71:p.frames[53]!]))
        XCTAssertTrue(p.passed(p.frames))
        XCTAssertNil(ProbeTargets(original:[53:initial[53]!],screen:display))
    }

    func testWindowReadbackEndToEndOnWidePortraitAndNegativeOriginDisplays() throws {
        for bounds in [CGRect(x:0,y:0,width:3440,height:1440), CGRect(x:0,y:0,width:1720,height:720),
                       CGRect(x:-1440,y:-328,width:1440,height:900), CGRect(x:1300,y:12,width:1080,height:1920)] {
            var area = bounds
            area.origin.y += 30
            area.size.height -= 89
            let display = Display(key:"test",name:"Display",area:area,bounds:bounds,space:1)
            let plan = try XCTUnwrap(ProbeTargets(original:initial,screen:display))
            var readback = initial
            for (id,goal) in plan.frames {
                var f = readback[id]!
                let result = WindowPlacement.perform(current:f,target:goal,write:{ command in
                    switch command {
                    case .origin(let p): f.origin = p
                    case .size(let s): f.size = s
                    }
                    return .success
                },read:{f})
                XCTAssertEqual(result,goal)
                readback[id] = result
            }
            XCTAssertTrue(plan.passed(readback))
            let a = readback[53]!, b = readback[71]!
            if display.portrait { XCTAssertEqual(a.maxY+8,b.minY) }
            else { XCTAssertEqual(a.maxX+8,b.minX) }
        }
    }
}
