import XCTest
import ApplicationServices
@testable import FoldSpace

/// In-memory WindowServer and AX fixtures. Do not query or move real windows.
final class WindowAccessTests: XCTestCase {
    private let frame = CGRect(x: -1310, y: 28, width: 800, height: 610)
    private let owner = pid_t(925_001)

    func testWindowMetadataUsesNumericConversionAndRejectsPanelsAndSelf() throws {
        let values: NSMutableDictionary = [
            kCGWindowNumber: NSNumber(value: UInt64(12123)),
            kCGWindowOwnerPID: NSNumber(value: Int(owner)),
            kCGWindowLayer: NSNumber(value: Int32(0)),
            kCGWindowAlpha: NSNumber(value: Float(0.9)),
            kCGWindowBounds: frame.dictionaryRepresentation
        ]
        let row = try XCTUnwrap(WindowRow.decode(values))
        XCTAssertEqual(row.pid, owner)
        XCTAssertEqual(row.frame, frame)
        XCTAssertEqual(row.id, 12123)
        values[kCGWindowLayer] = 3
        XCTAssertNil(WindowRow.decode(values))
        values[kCGWindowLayer] = 0
        values[kCGWindowAlpha] = 0
        XCTAssertNil(WindowRow.decode(values))
        values[kCGWindowAlpha] = 1
        values[kCGWindowOwnerPID] = getpid()
        XCTAssertNil(WindowRow.decode(values))
        values[kCGWindowOwnerPID] = Int(owner)
        values.removeObject(forKey: kCGWindowBounds)
        XCTAssertNil(WindowRow.decode(values))
    }

    func testDirectMatchesCannotBeStolenBySameFrameTabsOrOtherOwners() {
        let hints = [
            WindowHint(number: nil, previous: nil, frame: frame),
            WindowHint(number: 4, previous: 2, frame: frame),
            WindowHint(number: nil, previous: 3, frame: frame),
            WindowHint(number: 99, previous: nil, frame: frame)
        ]
        let rows = [
            WindowRow(id: 4, pid: owner, frame: frame),
            WindowRow(id: 3, pid: owner, frame: frame),
            WindowRow(id: 2, pid: owner, frame: frame),
            WindowRow(id: 99, pid: owner+1, frame: frame)
        ]
        XCTAssertEqual(WindowHint.match(hints, rows: rows, owner: owner), [2, 4, 3, nil])
    }

    func testUnavailableOrStaleWindowIDFallsBackToNearestCompatibleBoundsOnly() {
        let hints = [
            WindowHint(number: 101, previous: 101, frame: frame),
            WindowHint(number: nil, previous: nil, frame: frame.offsetBy(dx: 1500, dy: 12))
        ]
        let rows = [
            WindowRow(id: 1, pid: owner, frame: frame.offsetBy(dx: 8, dy: 1)),
            WindowRow(id: 2, pid: owner, frame: frame.offsetBy(dx: 0.5, dy: 2.5))
        ]
        XCTAssertEqual(WindowHint.match(hints, rows: rows, owner: owner), [2, nil])
    }

    func testDialogAndSheetFilteringRequiresNormalControlsForUnknownWindows() {
        func valid(_ role: String?, _ subrole: String?, modal: Bool = false, controls: Bool = true) -> Bool {
            WindowHint.isOrdinary(role: role, subrole: subrole, modal: modal, hasControls: controls)
        }
        XCTAssertTrue(valid(kAXWindowRole, kAXStandardWindowSubrole, controls: false))
        XCTAssertTrue(valid(kAXWindowRole, "AXUnknown"))
        XCTAssertTrue(valid(kAXWindowRole, nil))
        XCTAssertFalse(valid(kAXWindowRole, "AXUnknown", controls: false))
        XCTAssertFalse(valid(kAXWindowRole, kAXStandardWindowSubrole, modal: true))
        XCTAssertFalse(valid(kAXWindowRole, kAXDialogSubrole))
        XCTAssertFalse(valid(kAXWindowRole, kAXFloatingWindowSubrole))
        XCTAssertFalse(valid(kAXSheetRole, nil))
    }

    func testShrinksBeforeMovingAndVerifiesFinalPosition() {
        let target = CGRect(x: 20, y: 47, width: 500, height: 420)
        var calls = [WindowPlacement.Mutation]()
        let actual = WindowPlacement.perform(current: frame, target: target, write: { calls.append($0); return .success },
                                              read: { target })
        XCTAssertEqual(actual, target)
        XCTAssertEqual(calls, [.size(target.size), .origin(target.origin)])
    }

    func testGrowthThatShiftsAWindowGetsOnePositionCorrection() {
        let target = CGRect(x: 0, y: 50, width: 1100, height: 820)
        var calls = [WindowPlacement.Mutation]()
        var readings = [target.offsetBy(dx: 30, dy: 1), target]
        let actual = WindowPlacement.perform(current: frame, target: target, write: { calls.append($0); return .success },
                                              read: { readings.removeFirst() })
        XCTAssertEqual(actual, target)
        XCTAssertEqual(calls, [.origin(target.origin), .size(target.size), .origin(target.origin)])
    }

    func testConstraintsReturnObservedSizeWithBoundedRetries() {
        var writes = 0
        let target = CGRect(origin: frame.origin, size: CGSize(width: 450, height: 300))
        let actual = WindowPlacement.perform(current: frame, target: target,
                                              write: { _ in writes += 1; return .success }, read: { self.frame })
        XCTAssertEqual(actual, frame)
        XCTAssertEqual(writes, 2)
    }

    func testUnsuccessfulWriteIsNotLearnedAsWindowMinimum() {
        let target = frame.insetBy(dx: 100, dy: 100)
        XCTAssertNil(WindowPlacement.perform(current: frame, target: target,
                                             write: { _ in .cannotComplete }, read: { self.frame }))
        XCTAssertNil(WindowPlacement.perform(current: frame, target: target,
                                             write: { _ in .apiDisabled }, read: { XCTFail(); return self.frame }))
        XCTAssertEqual(WindowPlacement.perform(current: frame, target: target,
                                               write: { _ in .cannotComplete }, read: { target }), target)
        XCTAssertNil(WindowPlacement.perform(current: frame, target: target, write: { _ in .success }, read: { nil }))
    }

    func testIgnoredMovesAndGrowthDoNotProduceStaleResults() {
        for target in [frame.offsetBy(dx: 30, dy: 0), frame.insetBy(dx: -50, dy: -40)] {
            var writes = 0
            let result = WindowPlacement.perform(current: frame, target: target,
                                                 write: { _ in writes += 1; return .success }, read: { self.frame })
            XCTAssertNil(result)
            XCTAssertLessThanOrEqual(writes, 4)
        }
    }
}
