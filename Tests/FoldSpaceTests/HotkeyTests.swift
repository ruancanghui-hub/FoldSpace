import XCTest
import AppKit
@testable import FoldSpace

final class HotkeyTests: XCTestCase {
    private func withPreferences(_ body: (UserDefaults) -> Void) {
        let suite = "FoldSpaceTests." + UUID().uuidString
        let preferences = UserDefaults(suiteName: suite)!
        defer { preferences.removePersistentDomain(forName: suite) }
        body(preferences)
    }

    func testKeyboardDefaultsAndNoRegistrationsBeforeOnboarding() {
        withPreferences { defaults in
            let keys = Hotkeys(defaults: defaults)
            XCTAssertTrue(keys.enabled)
            XCTAssertEqual(keys.tabModifiers, .option)
            XCTAssertEqual(keys.label(.tab), "⌥⇥")
            XCTAssertEqual(keys.label(.tabBack), "⌥⇧⇥")
            XCTAssertEqual(keys.label(.left), "⌃⌥←")
            XCTAssertEqual(keys.label(.primary), "⌃⌥↩")
            XCTAssertEqual(keys.label(.stackNext), "⌃⌥`")
            XCTAssertEqual(keys.label(.stackPrevious), "⌃⌥⇧`")
            XCTAssertNil(keys.warning)
            XCTAssertEqual(Action.allCases.count, 31)
            let labels = Action.allCases.map(keys.label)
            XCTAssertFalse(labels.contains(""))
            XCTAssertEqual(Set(labels).count, labels.count)
        }
    }

    func testPausingReleasesTabAndLayoutBindings() {
        withPreferences { defaults in
            let keys = Hotkeys(defaults: defaults)
            keys.setTilingPaused(true)
            let retained = Action.allCases.filter { keys.shouldRegister($0.rawValue) }
            XCTAssertEqual(retained, [.toggle, .cheat])
            XCTAssertFalse(keys.shouldRegister("setup.example"))
            keys.setTilingPaused(false)
            XCTAssertTrue(Action.allCases.allSatisfy { keys.shouldRegister($0.rawValue) })
            XCTAssertTrue(keys.shouldRegister("setup.example"))
        }
    }

    func testAllPrefixesRemainDistinct() {
        withPreferences { defaults in
            for prefix in ["⌃⌥", "⌥⌘", "⌃⇧"] {
                defaults.set(prefix, forKey: "keys.prefix")
                let keys = Hotkeys(defaults: defaults)
                XCTAssertEqual(keys.label(.left), prefix + "←")
                XCTAssertEqual(keys.label(.tab), "⌥⇥")
                let labels = Action.allCases.map(keys.label)
                XCTAssertEqual(Set(labels).count, labels.count)
            }
        }
    }

    func testDisabledBindingsAndSetupRemovalSurviveRestart() {
        withPreferences { defaults in
            defaults.set(Data(#"{"toggle":{"key":-1,"carbon":0},"setup.id":{"key":123,"carbon":2048}}"#.utf8),
                         forKey: "keys.overrides")
            let keys = Hotkeys(defaults: defaults)
            keys.enabled = false
            keys.updateSetups(["id": "Studio"])
            XCTAssertEqual(keys.label(.toggle), "")
            XCTAssertEqual(keys.setupLabel("id"), "⌥←")
            keys.updateSetups(["id": "Studio 2"])
            XCTAssertEqual(keys.setupLabel("id"), "⌥←")
            keys.updateSetups([:])
            let restored = Hotkeys(defaults: defaults)
            XCTAssertFalse(restored.enabled)
            XCTAssertEqual(restored.label(.toggle), "")
            XCTAssertEqual(restored.setupLabel("id"), "")
            XCTAssertEqual(restored.label(.right), "⌃⌥→")
        }
    }
}
