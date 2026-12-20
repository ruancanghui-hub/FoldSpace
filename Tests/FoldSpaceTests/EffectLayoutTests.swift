import XCTest
@testable import FoldSpace

final class EffectLayoutTests: XCTestCase {
    func testSelectingAnotherMemberDoesNotRotateTheMarks() {
        let first: [WID] = [1,2,3]
        XCTAssertEqual(EffectLayout.anchored([2,3,1], previous: first), first)
        XCTAssertEqual(EffectLayout.anchored([4,1,2,3], previous: first), [1,2,3,4])
        XCTAssertEqual(EffectLayout.anchored([3,2], previous: first), [2,3])
        XCTAssertEqual(EffectLayout.anchored([6,5,4], previous: first), [6,5,4])
        XCTAssertTrue(EffectLayout.anchored([], previous: first).isEmpty)
    }

    func testVisibleChipsAlwaysIncludeTheActiveWindow() {
        XCTAssertTrue(EffectLayout.chipRange(count: 0, selected: 0, capacity: 1).isEmpty)
        for count in 1...15 {
            for selected in 0..<count {
                for capacity in 1...6 {
                    let range = EffectLayout.chipRange(count: count, selected: selected, capacity: capacity)
                    XCTAssertTrue(range.contains(selected))
                    XCTAssertGreaterThanOrEqual(range.lowerBound, 0)
                    XCTAssertLessThanOrEqual(range.upperBound, count)
                    XCTAssertEqual(range.count, min(count, capacity))
                }
            }
        }
    }

    func testDisplayWithLargestIntersectionAndNoOffscreenGrip() {
        let left = CGRect(x:-1440, y:-180, width:1440, height:900)
        let main = CGRect(x:0,y:26,width:1512,height:922)
        let screens = ["left":left, "main":main]
        let straddling = CGRect(x:-200, y:200, width:590, height:400)
        XCTAssertEqual(EffectLayout.screen(for: straddling, in:screens), "main")
        XCTAssertEqual(EffectLayout.screen(for: left, in:screens), "left")
        XCTAssertNil(EffectLayout.screen(for: main, in: ["left":left]))
        XCTAssertNil(EffectLayout.screen(for: .zero, in:screens))
        XCTAssertNil(EffectLayout.screen(for: .null, in:screens))
    }
}
