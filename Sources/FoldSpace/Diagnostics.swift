import Foundation
import ImageIO

/// Read-only smoke check of the installed product. No window observation,
/// hotkey registration, permission requests, or changes to the desktop.
@MainActor
enum Diagnostics {
    static func run() throws {
        fputs("Checking bundle\n", stderr)
        guard let icns = Bundle.main.url(forResource: "FoldSpace", withExtension: "icns"),
              let source = CGImageSourceCreateWithURL(icns as CFURL, nil), CGImageSourceGetCount(source) > 0,
              Bundle.main.bundleIdentifier == "com.foldspace.desktop" else { throw CocoaError(.fileReadCorruptFile) }
        let display = Display(key:"local",name:"Mac",area:CGRect(x:0,y:28,width:1440,height:840),
                              bounds:CGRect(x:0,y:0,width:1440,height:900),space:1)
        var checks = 0
        for layout in Layout.allCases {
            let g = Geometry(area:display.area,layout:layout)
            for n in 1...g.capacity {
                let frames = g.frames(count:n)
                guard frames.count == n, frames.allSatisfy({ !$0.isEmpty && display.area.contains($0) }) else {
                    throw CocoaError(.validationMissingMandatoryProperty)
                }
                checks += 1
            }
        }
        fputs("Layout checks passed\n", stderr)
        var board = Board()
        board.adjust(to:3,float:false)
        for w in 1...4 { board.add(WID(w),active:1,preferMain:false,float:false) }
        guard board.fronts == [4,2,3] else { throw CocoaError(.coderInvalidValue) }
        board.remove(4)
        guard board.fronts == [1,2,3] else { throw CocoaError(.coderInvalidValue) }
        print("FoldSpace OK | \(checks) layouts | stacking | icon | bundle")
    }
}
