import AppKit
import XCTest
@testable import FoldSpace

final class MouseTests: XCTestCase {
    private let main = Display(key:"main",name:"Main",area:CGRect(x:0,y:25,width:1440,height:845),
                               bounds:CGRect(x:0,y:0,width:1440,height:900),space:1)
    private let external = Display(key:"other",name:"Other",area:CGRect(x:-3440,y:25,width:3440,height:1385),
                                   bounds:CGRect(x:-3440,y:0,width:3440,height:1440),space:2)

    private var title: DragSession {
        let frame = main.geometry(Preferences()).frames(count:2)[0]
        return DragSession(id:1,initial:frame,screen:main,origin:CGPoint(x:frame.midX,y:frame.minY+18))
    }

    func testPlainDragOnlyTransfersToOtherScreen() {
        let drag = title
        XCTAssertEqual(drag.intent(frame:drag.initial,destination:main,blocked:false),.unchanged)
        let frame = drag.initial.offsetBy(dx:650,dy:80)
        XCTAssertEqual(drag.intent(frame:frame,destination:main,blocked:false),.restore)
        XCTAssertEqual(drag.intent(frame:frame,destination:nil,blocked:false),.restore)
        XCTAssertEqual(drag.intent(frame:frame,destination:external,blocked:false),.transfer)
        XCTAssertEqual(drag.intent(frame:frame,destination:external,blocked:true),.transfer)
    }

    func testOnlyModifiersAtReleaseDetermineSwapAndStack() {
        var drag = title
        let frame = drag.initial.offsetBy(dx:730,dy:0)
        drag.modifiers([.command])
        XCTAssertEqual(drag.intent(frame:frame,destination:main,blocked:false),.swap)
        XCTAssertEqual(drag.intent(frame:frame,destination:external,blocked:false),.swap)
        drag.modifiers([.command,.option])
        XCTAssertEqual(drag.intent(frame:frame,destination:main,blocked:false),.stack)
        XCTAssertEqual(drag.intent(frame:frame,destination:external,blocked:false),.stack)
        drag.modifiers([.option])
        XCTAssertEqual(drag.intent(frame:frame,destination:main,blocked:false),.restore)
        drag.modifiers([])
        XCTAssertEqual(drag.intent(frame:frame,destination:external,blocked:false),.transfer)
    }

    func testFloatingWindowBlocksSwapAndStackEvenAcrossScreens() {
        var drag = title
        let frame = drag.initial.offsetBy(dx:-2000,dy:20)
        for flags: NSEvent.ModifierFlags in [[.command],[.command,.option]] {
            drag.modifiers(flags)
            XCTAssertEqual(drag.intent(frame:frame,destination:main,blocked:true),.restore)
            XCTAssertEqual(drag.intent(frame:frame,destination:external,blocked:true),.restore)
        }
    }

    func testSharedEdgeResizeNeverSwapsAndPreservesGap() throws {
        let p = Preferences()
        let b = Board(stacks:[Stack(1),Stack(2)],limit:2)
        let slots = main.geometry(p).frames(count:2)
        let right = slots[1]
        var drag = DragSession(id:2,initial:right,screen:main,origin:CGPoint(x:right.minX,y:right.midY))
        drag.modifiers([.command,.option])
        let frame = CGRect(x:right.minX-100,y:right.minY,width:right.width+100,height:right.height)
        XCTAssertEqual(drag.intent(frame:frame,destination:external,blocked:false),.resize)
        var after = p
        after.plans[main.context] = ScreenPlan(splits:try XCTUnwrap(drag.splits(frame:frame,board:b,slots:slots,prefs:p)))
        let result = main.geometry(after).frames(count:2)
        XCTAssertEqual(result[1],frame)
        XCTAssertEqual(result[0].width,slots[0].width-100)
        XCTAssertEqual(result[1].minX-result[0].maxX,p.effectiveGap)
    }

    func testOuterEdgeIgnoredAndMissingSlotDoesNotCorruptLayout() {
        let p = Preferences()
        let b = Board(stacks:[Stack(1),Stack(2)],limit:2)
        let slots = main.geometry(p).frames(count:2)
        let frame = CGRect(x:slots[0].minX+50,y:slots[0].minY,width:slots[0].width-50,height:slots[0].height)
        XCTAssertEqual(title.splits(frame:frame,board:b,slots:slots,prefs:p),Splits())
        XCTAssertNil(title.splits(frame:frame,board:b,slots:[slots[0],.null],prefs:p))
        XCTAssertNil(title.splits(frame:frame,board:b,slots:[],prefs:p))
    }

    func testAdjacentEdgesPreferEventWindowThenExactHit() {
        let rects = [WID(1): CGRect(x:0,y:0,width:600,height:600),
                     WID(2): CGRect(x:602,y:0,width:600,height:600)]
        let point = CGPoint(x:603,y:200)
        XCTAssertEqual(DragSession.hit(point,eventID:1,ordered:[2,1]) { rects[$0] },1)
        XCTAssertEqual(DragSession.hit(point,eventID:nil,ordered:[1,2]) { rects[$0] },2)
        XCTAssertNil(DragSession.hit(CGPoint(x:-300,y:200),eventID:1,ordered:[1,2]) { rects[$0] })
    }

    func testStackMinimumSurvivesTemporaryFloatingSlot() throws {
        let p = Preferences()
        let b = Board(stacks:[Stack(1),Stack(2),Stack([3,4],front:3)],limit:3)
        let slots = main.geometry(p).frames(count:2)
        let left = slots[0]
        let frame = CGRect(x:left.minX,y:left.minY,width:left.width+100,height:left.height)
        let minimums = [CGSize.zero, CGSize(width:5000,height:5000), slots[1].size]
        let cuts = try XCTUnwrap(title.splits(frame:frame,board:b,slots:[left,.null,slots[1]],prefs:p,minimums:minimums))
        XCTAssertEqual(cuts,Splits())
    }
}
