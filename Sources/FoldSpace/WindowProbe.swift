import AppKit

/// Use the same automatic layout path as a new desktop. A response to AXSet
/// alone is not a pass: two changed, non-overlapping frames must be read back.
struct ProbeTargets {
    let original: [WID:CGRect]
    let frames: [WID:CGRect]

    init?(original: [WID:CGRect], screen: Display) {
        guard original.count == 2 else { return nil }
        var p = Preferences()
        p.count = 2
        p.layout = .grid
        var b = Board()
        let ids = original.keys.sorted()
        var saved = [WID:ReturnSlot]()
        _ = b.reconcile(members:ids,display:screen,prefs:p,old:[:],
                        live:original.mapValues{ WindowFootprint(pid:1,frame:$0) },
                        current:ids.first,previous:nil,recent:[],suspended:&saved)
        let plan = Placement(b,geometry:screen.geometry(p),minimums:[:])
        guard plan.rects.count == 2, !plan.rects[0].intersects(plan.rects[1]),
              plan.rects.allSatisfy({ !$0.isEmpty && screen.area.contains($0) }) else { return nil }
        self.original = original
        self.frames = Dictionary(uniqueKeysWithValues:zip(plan.groups.map(\.front), plan.rects))
    }
    func passed(_ actual: [WID:CGRect]) -> Bool {
        guard actual.count == 2, let a = actual.values.first, let b = actual.values.dropFirst().first,
              !a.intersects(b) else { return false }
        return frames.allSatisfy { id, goal in
            guard let now = actual[id], let before = original[id] else { return false }
            return !TilingReport.reached(before,now) && TilingReport.reached(now,goal)
        }
    }
}

final class WindowProbe {
    static let identifier = "com.foldspace.desktop.check"
    enum Outcome {
        case passed, permission, launch, screen, inventory, move
        var message:String {
            switch self {
            case .passed: return L("分屏验证通过","Tiling verified")
            case .permission: return L("请允许 FoldSpace 使用辅助功能。","Allow Accessibility for FoldSpace.")
            case .launch: return L("测试工具未启动，请使用完整的 FoldSpace.app。","The test tool could not start. Use the complete FoldSpace.app bundle.")
            case .screen: return L("当前桌面没有足够的分屏空间。","Not enough room on this desktop.")
            case .inventory: return L("未能识别两个测试窗口。请在普通桌面重试。","Could not find both test windows. Retry on a regular desktop.")
            case .move: return L("已找到窗口，但实际位置与目标不符。","Both windows were found but did not reach their targets.")
            }
        }
    }
    private var helper: NSRunningApplication?
    private let adapter = WindowAccess()
    private var completed = false
    private var completion: ((Outcome,String)->Void)?
    private var targets: ProbeTargets?
    private var moves = 0
    private var awaitingConfirmation = false
    private var deadline = 0.0
    private var screen:Display?
    private var lastFrames = [WID:CGRect]()
    private var writesFailed = 0
    private var uptime: TimeInterval { ProcessInfo.processInfo.systemUptime }

    func start(on display:Display?, completion:@escaping (Outcome,String)->Void) {
        self.completion = completion
        self.screen = display
        guard display != nil else { finish(.screen); return }
        let url = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/FoldSpaceCheck.app")
        guard Bundle(url:url)?.bundleIdentifier == Self.identifier else { finish(.launch); return }
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        config.arguments = ["--tiling-check",languageChoice]
        deadline = uptime + 10
        DispatchQueue.main.asyncAfter(deadline:.now()+10) { [weak self] in
            guard let self, !self.completed else { return }
            self.finish(self.helper == nil ? .launch : self.targets == nil ? .inventory : .move)
        }
        NSWorkspace.shared.openApplication(at:url,configuration:config) { [weak self] app,_ in
            DispatchQueue.main.async {
                guard let self, !self.completed else { return }
                guard let app, app.bundleIdentifier == Self.identifier,
                      app.processIdentifier != getpid(), !app.isTerminated,
                      app.bundleURL?.resolvingSymlinksInPath().standardizedFileURL.path ==
                      url.resolvingSymlinksInPath().standardizedFileURL.path else { self.finish(.launch); return }
                self.helper = app
                self.again(after:0.35)
            }
        }
    }

    private func again(after delay:Double) {
        DispatchQueue.main.asyncAfter(deadline:.now()+delay) { [weak self] in self?.check() }
    }
    private func check() {
        guard !completed, let helper else { return }
        guard AXIsProcessTrusted() else { finish(.permission); return }
        guard uptime < deadline, !helper.isTerminated else { finish(targets == nil ? .inventory : .move); return }
        guard let d = screen, Display.connected().contains(where: { $0.key == d.key && $0.area == d.area })
        else { finish(.screen); return }
        let candidates = adapter.scan(onlyPID:helper.processIdentifier).filter {
            $0.eligible && $0.pid == helper.processIdentifier && $0.bundle == Self.identifier
        }
        if adapter.scanStats.apiDisabled { finish(.permission); return }
        guard candidates.count == 2 else { again(after:0.25); return }
        lastFrames = Dictionary(uniqueKeysWithValues:candidates.map { ($0.id,$0.frame) })
        if targets == nil { targets = ProbeTargets(original:lastFrames,screen:d) }
        guard let targets else { finish(.screen); return }
        if moves > 0 && targets.passed(lastFrames) {
            // Keep the two windows visible briefly, then verify once more to
            // catch providers that asynchronously snap back to their old size.
            if !awaitingConfirmation { awaitingConfirmation = true; again(after:1.1) }
            else { finish(.passed) }
            return
        }
        awaitingConfirmation = false
        guard moves < 3 else { finish(.move); return }
        for window in candidates {
            guard let frame = targets.frames[window.id] else { finish(.inventory); return }
            if adapter.place(window,frame:frame) == nil { writesFailed += 1 }
        }
        moves += 1
        again(after:0.36)
    }

    func cancel() {
        completed = true
        helper?.terminate()
        helper = nil
        completion = nil
        adapter.stop()
    }
    private func finish(_ result:Outcome) {
        guard !completed else { return }
        let stats = adapter.scanStats
        let callback = completion
        let sizes = lastFrames.keys.sorted().compactMap { id -> String? in
            guard let f = lastFrames[id] else { return nil }
            return "\(Int(f.width)) × \(Int(f.height))"
        }.joined(separator:"  ·  ")
        let line = "CG \(stats.visibleCount)   AX \(stats.axCount)   \(L("可调整","Resizable")) \(stats.eligibleCount)   \(L("写入失败","Failed writes")) \(writesFailed)"
        cancel()
        callback?(result,line + (sizes.isEmpty ? "" : "\n" + sizes))
    }
}

extension Manager {
    func runWindowCheck() {
        guard !checkingWindows else { return }
        closeMenu()
        guard recheckTrust(report:true) else { showAccess(); return }
        guard !access.stageManager else {
            let alert = NSAlert()
            alert.messageText = L("台前调度已开启","Stage Manager is on")
            alert.informativeText = L("请在控制中心关闭台前调度，平铺将自动恢复。","Turn off Stage Manager in Control Center to resume tiling.")
            NSApp.activate(ignoringOtherApps:true)
            alert.runModal()
            return
        }
        let probe = WindowProbe()
        self.probe = probe
        checkingWindows = true
        hoverTask?.cancel()
        effects.hide()
        roomAdvice.hide()
        probe.start(on:screens.at(Display.mouse) ?? display) { [weak self] result, details in
            guard let self else { return }
            self.probe = nil
            let alert = NSAlert()
            alert.alertStyle = result == .passed ? .informational : .warning
            alert.messageText = result.message
            let success = L("两个独立测试窗口已分开，系统读回的位置和大小均符合布局。","Both test windows moved. Their reported positions and sizes match the layout.")
            let advice = L("请确认授权的是当前副本，并暂停其他分屏软件后重试。","Check access for this copy, then pause any other window managers and try again.")
            alert.informativeText = (result == .passed ? success : advice) + "\n\n" + details + "\n" + Bundle.main.bundleURL.path
            alert.addButton(withTitle:L("完成","Done"))
            if result == .passed && !self.tilingEnabled { alert.addButton(withTitle:L("开启自动平铺","Start tiling")) }
            if result == .permission { alert.addButton(withTitle:L("重新检查","Check again")) }
            NSApp.activate(ignoringOtherApps:true)
            let act = alert.runModal() == .alertSecondButtonReturn
            self.checkingWindows = false
            if act && result == .passed { self.setTilingEnabled(true) }
            if act && result == .permission { self.showAccess() }
            self.schedule(0.25)
        }
    }
}
