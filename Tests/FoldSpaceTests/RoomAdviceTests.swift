import XCTest
@testable import FoldSpace

final class RoomAdviceTests: XCTestCase {
    func testSmallerCountMustFitTheWholeStack() {
        var b = Board()
        b.limit = 3
        b.stacks = [Stack(1), Stack(2), Stack([3,4], front: 3)]
        let g = Geometry(area: CGRect(x:0,y:0,width:1440,height:900), layout:.grid,
                         gap:8,edges:Edges(),ratio:0.5,splits:Splits())
        let next = RoomProposal.smaller(b, for:4, float:false) { trial in
            // An app in the right stack needs enough room even when behind.
            let minimums = trial.stacks.map { st in
                CGSize(width: st.ids.contains(4) ? 900 : (st.ids.contains(3) ? 800 : 0), height:0)
            }
            return g.frames(count:trial.stacks.count,minimums:minimums).count == trial.stacks.count
        }
        XCTAssertEqual(next?.limit, 1)
        XCTAssertEqual(next?.fronts, [4])
        XCTAssertEqual(Set(next?.ids ?? []), Set([1,2,3,4]))
        XCTAssertEqual(b.fronts, [1,2,3])
    }

    func testLargestUsableCountAndNoImpossibleSuggestion() {
        var b = Board()
        b.limit = 4
        b.stacks = [Stack(1),Stack(2),Stack(3),Stack(4)]
        let next = RoomProposal.smaller(b, for:3, float:true) { $0.stacks.count <= 2 }
        XCTAssertEqual(next?.fronts, [3,2])
        XCTAssertEqual(next?.waiting, [1,4])
        XCTAssertNil(RoomProposal.smaller(b, for:3, float:false) { _ in false })
        XCTAssertNil(RoomProposal.smaller(b, for:7, float:false) { _ in true })
    }

    func testPlacementUsesTheVisibleDisplayInAXCoordinates() {
        let area = CGRect(x:-1440,y:-200,width:1440,height:880)
        let card = CGSize(width:316,height:175)
        let window = CGRect(x:-1400,y:-140,width:900,height:500)
        let result = RoomProposal.anchor(window:window,area:area,card:card,top:900)
        XCTAssertEqual(result.midX,window.midX)
        XCTAssertEqual(result.maxY,900-window.minY-42)
        let low = RoomProposal.anchor(window:window.offsetBy(dx:800,dy:700),area:area,card:card,top:900)
        XCTAssertLessThanOrEqual(low.maxX,area.maxX)
        XCTAssertGreaterThanOrEqual(low.minY,900-area.maxY)
    }
}
