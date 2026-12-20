import AppKit

// This auxiliary app never queries other processes. It just provides two ordinary
// resizable AppKit windows for FoldSpace's user-initiated, cross-process test.
final class TestWindows: NSObject, NSApplicationDelegate {
    var windows: [NSWindow] = []
    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let screen = NSScreen.main else { NSApp.terminate(nil); return }
        NSWindow.allowsAutomaticWindowTabbing = false
        let option = CommandLine.arguments.last ?? "system"
        let language = option == "system" ? Locale.preferredLanguages.first ?? "en" : option
        let labels: (String,String)
        switch language.prefix(2) {
        case "zh": labels = ("分屏验证","分屏测试窗口 · 稍后自动关闭")
        case "es": labels = ("Prueba de mosaico","Ventana de prueba · Se cerrará sola")
        case "ja": labels = ("分割テスト","テストウインドウ · 自動的に閉じます")
        case "ko": labels = ("분할 테스트","테스트 윈도우 · 자동으로 닫힙니다")
        default: labels = ("Tiling check","Test window · Closes automatically")
        }
        for index in 0..<2 {
            let rect = screen.visibleFrame
            let frame = NSRect(x:rect.midX - 180 + CGFloat(index * 38), y:rect.midY - 120 + CGFloat(index * 32),
                               width:340,height:210)
            let window = NSWindow(contentRect:frame,styleMask:[.titled,.resizable,.closable,.miniaturizable],
                                  backing:.buffered,defer:false,screen:screen)
            window.setFrameOrigin(frame.origin)
            window.isReleasedWhenClosed = false
            window.isRestorable = false
            window.title = "FoldSpace · " + labels.0 + " \(index+1)"
            window.backgroundColor = index == 0 ? NSColor.systemIndigo : NSColor.systemTeal
            window.titlebarAppearsTransparent = true
            let number = NSTextField(labelWithString: "\(index + 1)")
            number.textColor = .white
            number.font = .systemFont(ofSize:64,weight:.bold)
            let label = NSTextField(labelWithString:labels.1)
            label.textColor = .white
            let stack = NSStackView(views:[number,label])
            stack.orientation = .vertical
            stack.alignment = .centerX
            stack.translatesAutoresizingMaskIntoConstraints = false
            let content = window.contentView!
            content.addSubview(stack)
            NSLayoutConstraint.activate([stack.centerXAnchor.constraint(equalTo:content.centerXAnchor),
                                         stack.centerYAnchor.constraint(equalTo:content.centerYAnchor)])
            windows.append(window)
            window.makeKeyAndOrderFront(nil)
        }
        NSApp.activate(ignoringOtherApps:true)
        DispatchQueue.main.asyncAfter(deadline:.now()+15) { NSApp.terminate(nil) }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication) -> Bool { true }
}

if CommandLine.arguments.contains("--tiling-check") {
    let app = NSApplication.shared
    let delegate = TestWindows()
    app.setActivationPolicy(.regular)
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
}
