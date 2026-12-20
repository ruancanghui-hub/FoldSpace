import SwiftUI
import AppKit

@main
enum FoldSpaceApp {
    private static let delegate = AppDelegate()
    @MainActor static func main() {
        if CommandLine.arguments.dropFirst().first == "--self-check" {
            do { try Diagnostics.run() }
            catch { fputs("Self-check failed: \(error)\n", stderr); exit(1) }
            return
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        app.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private lazy var model = Manager()
    private var item: NSStatusItem!
    private let panel = NSPopover()
    private var preferences: NSWindow?
    private var welcome: NSWindow?
    private var lastSymbol = ""
    private var lastLanguage = ""
    private var reopening = false
    private var menuMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let others = NSRunningApplication.runningApplications(withBundleIdentifier:Bundle.main.bundleIdentifier ?? "com.foldspace.desktop")
        let args = CommandLine.arguments
        let prior = args.count == 3 && args[1] == "--recheck-from" ? pid_t(args[2]) : nil
        if let other = others.first(where: {
            $0.processIdentifier != getpid() && !$0.isTerminated &&
            !($0.processIdentifier == prior && $0.bundleURL?.standardizedFileURL == Bundle.main.bundleURL.standardizedFileURL)
        }) {
            if let location = other.bundleURL, location.standardizedFileURL != Bundle.main.bundleURL.standardizedFileURL {
                let alert = NSAlert()
                alert.messageText = L("另一份 FoldSpace 正在运行","A different copy of FoldSpace is running")
                alert.informativeText = location.path + "\n\n" + L("请先从菜单栏退出这份应用，再打开想授权的版本。","Quit this copy from the menu bar, then open the version you want to allow.")
                NSApp.activate(ignoringOtherApps:true)
                alert.runModal()
            }
            other.activate(options:[])
            NSApp.terminate(nil)
            return
        }
        item = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(togglePanel)
        item.button?.toolTip = "FoldSpace"
        panel.behavior = .transient
        panel.animates = true
        panel.delegate = self
        model.refreshStatus = { [weak self] in self?.updateIcon() }
        model.dismissWelcome = { [weak self] in self?.welcome?.close() }
        model.showWelcome = { [weak self] in self?.openTour() }
        model.showAccess = { [weak self] in self?.openTour(accessOnly:true) }
        model.reopenApp = { [weak self] in self?.relaunchForPermission() }
        model.showSettings = { [weak self] page in self?.settings(page) }
        model.closeMenu = { [weak self] in self?.panel.performClose(nil) }
        model.start()
        if !model.ready || !model.trusted { openTour(accessOnly:prior != nil) }
    }
    func applicationWillTerminate(_ notification: Notification) { model.stop() }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool) -> Bool {
        model.refresh()
        if welcome?.isVisible == true {
            NSApp.activate(ignoringOtherApps:true)
            welcome?.makeKeyAndOrderFront(nil)
        } else if model.ready && model.trusted { settings(.overview) } else { openTour() }
        return true
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func setupMenu() {
        let bar = NSMenu()
        let appItem = NSMenuItem()
        let app = NSMenu()
        let prefs = app.addItem(withTitle:L("设置…","Settings…"),action:#selector(openPreferences),keyEquivalent:",")
        prefs.target = self
        app.addItem(.separator())
        app.addItem(withTitle:L("退出 FoldSpace","Quit FoldSpace"),action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        appItem.submenu = app
        bar.addItem(appItem)
        let edit = NSMenu(title:L("编辑","Edit"))
        let group = NSMenuItem()
        group.submenu = edit
        bar.addItem(group)
        edit.addItem(withTitle:L("撤销","Undo"),action:Selector(("undo:")),keyEquivalent:"z")
        edit.addItem(withTitle:L("剪切","Cut"),action:#selector(NSText.cut(_:)),keyEquivalent:"x")
        edit.addItem(withTitle:L("复制","Copy"),action:#selector(NSText.copy(_:)),keyEquivalent:"c")
        edit.addItem(withTitle:L("粘贴","Paste"),action:#selector(NSText.paste(_:)),keyEquivalent:"v")
        edit.addItem(withTitle:L("全选","Select All"),action:#selector(NSText.selectAll(_:)),keyEquivalent:"a")
        let windows = NSMenu(title:L("窗口","Window"))
        let winItem = NSMenuItem()
        winItem.submenu = windows
        bar.addItem(winItem)
        windows.addItem(withTitle:L("关闭","Close"),action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        NSApp.mainMenu = bar
    }
    func updateIcon() {
        if lastLanguage != languageChoice {
            lastLanguage = languageChoice
            setupMenu()
            preferences?.title = L("FoldSpace 设置","FoldSpace Settings")
        }
        let symbol = !model.clean.isEmpty ? "rectangle.inset.filled" : (model.running ? "rectangle.split.2x1.fill" : "rectangle.split.2x1")
        guard symbol != lastSymbol else { return }
        lastSymbol = symbol
        let image = NSImage(systemSymbolName:symbol,accessibilityDescription:"FoldSpace")
            ?? NSImage(systemSymbolName:"macwindow",accessibilityDescription:"FoldSpace")
        image?.isTemplate = true
        item.button?.image = image
    }
    @objc func togglePanel() {
        if panel.isShown { panel.performClose(nil); return }
        guard let button = item.button else { return }
        model.refresh()
        model.selected = model.screens.at(Display.mouse)?.key
        let maxHeight = max(440,min(710,(button.window?.screen?.visibleFrame.height ?? 760)-55))
        panel.contentViewController = NSHostingController(rootView:MenuPanel(model:model,hotkeys:model.hotkeys,height:maxHeight))
        panel.show(relativeTo:button.bounds,of:button,preferredEdge:.minY)
        menuMonitor = NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] e in
            guard let self,self.panel.isShown else { return e }
            if e.keyCode == 53 { self.panel.performClose(nil); return nil }
            if e.keyCode == 43 && e.modifierFlags.contains(.command) { self.settings(.general); return nil }
            return e
        }
    }
    func popoverDidClose(_ notification:Notification) {
        model.selected = nil
        if let menuMonitor { NSEvent.removeMonitor(menuMonitor); self.menuMonitor = nil }
    }
    @objc func openPreferences() { settings(.general) }
    func settings(_ page:Page) {
        panel.performClose(nil)
        model.page = page
        if preferences == nil {
            let window = NSWindow(contentRect:NSRect(x:0,y:0,width:900,height:650),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
            window.isReleasedWhenClosed = false
            window.title = L("FoldSpace 设置","FoldSpace Settings")
            window.contentView = NSHostingView(rootView:PreferencesView(model:model).tint(foldTint))
            window.contentMinSize = NSSize(width:800,height:560)
            window.setContentSize(NSSize(width:900,height:650))
            window.center()
            window.setFrameAutosaveName("FoldSpacePreferences")
            preferences = window
        }
        NSApp.activate(ignoringOtherApps:true)
        preferences?.makeKeyAndOrderFront(nil)
    }
    private func relaunchForPermission() {
        guard !reopening else { return }
        if model.recheckTrust(report:true) { model.refresh(); return }
        reopening = true
        model.pendingPermission = true
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        config.arguments = ["--recheck-from",String(getpid())]
        NSWorkspace.shared.openApplication(at:Bundle.main.bundleURL,configuration:config) { [weak self] app,_ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.reopening = false
                if let app, app.processIdentifier != getpid(), !app.isTerminated {
                    NSApp.terminate(nil)
                } else { self.model.permissionFeedback = .restartFailed }
            }
        }
    }
    func openTour(accessOnly:Bool = false) {
        panel.performClose(nil)
        if welcome == nil {
            let w = NSWindow(contentRect:NSRect(x:0,y:0,width:608,height:524),styleMask:[.titled,.closable,.fullSizeContentView],backing:.buffered,defer:false)
            w.title = "FoldSpace"
            w.titleVisibility = .hidden
            w.titlebarAppearsTransparent = true
            w.appearance = NSAppearance(named:.darkAqua)
            w.isReleasedWhenClosed = false
            w.isMovableByWindowBackground = true
            w.center()
            welcome = w
        }
        welcome?.contentView = NSHostingView(rootView:WelcomeView(model:model, startAtAccess:accessOnly || model.resumeAccess) { [weak self] in
            self?.welcome?.close()
            if self?.preferences?.isVisible != true { NSApp.deactivate() }
        }.ignoresSafeArea())
        NSApp.activate(ignoringOtherApps:true)
        welcome?.makeKeyAndOrderFront(nil)
    }
}
