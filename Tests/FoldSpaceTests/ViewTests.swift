import SwiftUI
import AppKit
import XCTest
@testable import FoldSpace

final class ViewTests: XCTestCase {
    @MainActor func testEveryScreenRendersWithoutWindowControl() throws {
        _ = NSApplication.shared
        let originalLanguage = languageChoice
        let originalAppearance = NSApp.appearance
        defer { languageChoice = originalLanguage; NSApp.appearance = originalAppearance }
        let model = Manager()
        languageChoice = "zh-Hans"
        let display = Display(key:"local",name:"Mac",area:CGRect(x:0,y:28,width:1440,height:840),
                              bounds:CGRect(x:0,y:0,width:1440,height:900),space:1)
        model.screens = [display]
        model.selected = display.key
        model.trusted = false
        model.ready = false
        let output = ProcessInfo.processInfo.environment["FOLDSPACE_RENDER_DIR"].map { URL(fileURLWithPath:$0,isDirectory:true) }
        if let output { try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true) }
        var views = 0
        func render<V: View>(_ view: V, _ name: String, _ w: CGFloat, _ h: CGFloat, dark: Bool = false) throws {
            fputs("Render \(name)\n", stderr)
            let style: NSAppearance.Name = dark ? .darkAqua : .aqua
            NSApp.appearance = NSAppearance(named:style)
            let root = NSHostingView(rootView:view.frame(width:w,height:h)
                .background(Color(nsColor:.windowBackgroundColor))
                .environment(\.locale,Locale(identifier:"zh-Hans"))
                .environment(\.colorScheme,dark ? .dark : .light))
            root.sizingOptions = []
            root.appearance = NSApp.appearance
            root.frame = CGRect(x:0,y:0,width:w,height:h)
            root.layoutSubtreeIfNeeded()
            RunLoop.current.run(until:Date().addingTimeInterval(0.06))
            root.layoutSubtreeIfNeeded()
            guard let bitmap = root.bitmapImageRepForCachingDisplay(in:root.bounds) else {
                throw CocoaError(.coderInvalidValue)
            }
            root.cacheDisplay(in:root.bounds,to:bitmap)
            guard let data = bitmap.representation(using:.png,properties:[:]), data.count > 1000 else {
                throw CocoaError(.coderInvalidValue)
            }
            if let output { try data.write(to:output.appendingPathComponent(name + ".png"),options:.atomic) }
            views += 1
        }
        try render(WelcomeView(model:model,close:{}), "welcome",608,524,dark:true)
        model.permissionFeedback = .none
        try render(WelcomeView(model:model,startAtAccess:true,close:{}), "permission",608,524,dark:true)
        model.permissionFeedback = .notRecognized
        try render(WelcomeView(model:model,startAtAccess:true,close:{}), "permission-check",608,524,dark:true)
        model.trusted = true
        try render(WelcomeView(model:model,startAtAccess:true,close:{}), "permission-granted",608,524,dark:true)
        model.trusted = false
        model.permissionFeedback = .none
        try render(MenuPanel(model:model,hotkeys:model.hotkeys,height:710),"menu",336,710)
        model.trusted = true
        try render(MenuPanel(model:model,hotkeys:model.hotkeys,height:710),"menu-setup",336,710)
        model.ready = true
        try render(MenuPanel(model:model,hotkeys:model.hotkeys,height:710),"menu-empty",336,710)
        try render(TourLessons(model:model,start:{}),"tour",620,500,dark:true)
        model.ready = false
        model.trusted = false
        for page in Page.allCases {
            model.page = page
            try render(PreferencesView(model:model),page.rawValue,900,650)
        }
        XCTAssertEqual(views,Page.allCases.count + 8)
    }
}
