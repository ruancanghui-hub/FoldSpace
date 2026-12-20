import XCTest
@testable import FoldSpace

final class PermissionTests: XCTestCase {
    func testAlreadyGrantedNeverAsksAgain() {
        var check = PermissionCheck()
        XCTAssertEqual(check.request(isTrusted:{true},prompt:{ XCTFail("unexpected prompt"); return false }),.granted)
        XCTAssertFalse(check.prompted)
    }

    func testPromptIsAsynchronousAndRepeatedChecksDoNotPrompt() {
        var check = PermissionCheck()
        var allowed = false
        var prompts = 0
        func request() -> PermissionCheck.Result {
            check.request(isTrusted:{ allowed },prompt:{ prompts += 1; return false })
        }
        XCTAssertEqual(request(),.request)
        for _ in 0..<6 { XCTAssertEqual(request(),.waiting) }
        allowed = true
        XCTAssertEqual(request(),.granted)
        XCTAssertEqual(prompts,1)
    }

    func testGrantBetweenCheckAndPromptIsRecognized() {
        var check = PermissionCheck()
        XCTAssertEqual(check.request(isTrusted:{false},prompt:{true}),.granted)
    }

    func testPendingStepSurvivesRestartAndRevocation() {
        XCTAssertFalse(PermissionCheck.shouldResume(ready:false,pending:false,trusted:false))
        XCTAssertTrue(PermissionCheck.shouldResume(ready:false,pending:true,trusted:false))
        XCTAssertTrue(PermissionCheck.shouldResume(ready:false,pending:true,trusted:true))
        XCTAssertTrue(PermissionCheck.shouldResume(ready:true,pending:false,trusted:false))
        XCTAssertFalse(PermissionCheck.shouldResume(ready:true,pending:false,trusted:true))
    }

    func testResetRequiresExplicitConsentAndOnlyTargetsThisBundle() {
        for bundle: String? in [nil,"","com.example.other","com.foldspace.desktop"] {
            for confirmed in [true,false] {
                for trusted in [true,false] {
                    let result = PermissionCheck.resetArguments(bundleID:bundle,confirmed:confirmed,trusted:trusted)
                    if confirmed && !trusted && bundle == "com.foldspace.desktop" {
                        XCTAssertEqual(result, ["reset","Accessibility","com.foldspace.desktop"])
                    } else {
                        XCTAssertNil(result)
                    }
                }
            }
        }
    }
}
