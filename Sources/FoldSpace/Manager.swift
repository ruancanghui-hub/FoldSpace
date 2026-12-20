import AppKit
import SwiftUI
import ApplicationServices

final class Manager: ObservableObject {
    @Published var page = Page.overview
    @Published var trusted = AXIsProcessTrusted()
    @Published var stage = false
    @Published var permissionFeedback: PermissionCheck.Feedback = .none
    @Published var resettingAccess = false
    @Published var pendingPermission = UserDefaults.standard.bool(forKey:"access.pending") {
        didSet { UserDefaults.standard.set(pendingPermission,forKey:"access.pending") }
    }
    var permissionCheck = PermissionCheck()
    var showAccess: () -> Void = {}
    var reopenApp: () -> Void = {}
    @Published var ready = UserDefaults.standard.bool(forKey: "welcome.complete")
    @Published var screens = Display.connected()
    @Published var selected: String?
    @Published var dim = false { didSet { schedule() } }
    @Published var prefs = Preferences.load() {
        didSet {
            guard oldValue != prefs else { return }
            prefs.save()
            if oldValue.setups != prefs.setups { refreshShortcuts() }
            if oldValue.appearance != prefs.appearance || oldValue.icon != prefs.icon || oldValue.language != prefs.language {
                applyTheme()
            }
            if oldValue.layout != prefs.layout || oldValue.count != prefs.count { focused.removeAll() }
            schedule()
        }
    }
    @Published var lastSetup: String?
    @Published var clean: [String: Set<WID>] = [:]
    @Published var focused = [String: WID]()
    let access = WindowAccess()
    let hotkeys = Hotkeys()
    let effects = Effects()
    let switcher = Switcher()
    let veil = LaunchVeil()
    var showWelcome: () -> Void = {}
    var dismissWelcome: () -> Void = {}
    @Published var checkingWindows = false
    @Published var report = TilingReport()
    var probe: WindowProbe?
    var pairRequest: String?
    let roomAdvice = RoomAdvice()
    var showSettings: (Page) -> Void = { _ in }
    var refreshStatus: () -> Void = {}
    var closeMenu: () -> Void = {}

    var windows = [WID: LiveWindow]()
    var ordered = [WID]()
    var recent = [WID]()
    var current: WID?
    var active: LiveWindow? { current.flatMap { windows[$0] } }
    var frontScreen: Display? {
        if let id = current, let d = screens.first(where: { board($0).index(id) != nil }) { return d }
        return active.flatMap { screens.containing($0.frame) } ?? screens.at(Display.mouse) ?? screens.first
    }
    var display: Display? { screens.first { $0.key == selected } ?? frontScreen }
    var isClean: Bool { display.map { clean[$0.context] != nil } ?? false }
    var running: Bool { ready && trusted && prefs.enabled && !stage }
    var boards = [String: Board]()
    var frames = [String: [CGRect]]()
    var manual = Set<WID>()
    var manualOwners = [WID:pid_t]()
    var centered = Set<WID>()
    var suspended = [WID: ReturnSlot]()
    var noRoom = Set<WID>()
    var pendingSetup: PendingSetup?
    var drag: DragSession?
    var pointerMonitor: Any?
    var hoverTask: DispatchWorkItem?
    var edgePreviewTask: DispatchWorkItem?
    var hoverTarget: WID?
    var refreshTask: DispatchWorkItem?
    var checkTimer: Timer?
    private var wasRunning = false
    private var lastRefresh: TimeInterval = 0
    private var registered = false
    private var lastAttempts = [WID:(CGRect,CGRect,Date)]()
    private var learning = [WID:(CGSize,Date)]()
    private var tokens = [(NotificationCenter,NSObjectProtocol)]()
    private var week: String {
        String(Int((Calendar.current.dateInterval(of: .weekOfYear, for: Date())?.start.timeIntervalSince1970 ?? 0)))
    }
    private var counters = [String:Int]()
    private var period = ""
    var stats: [String:Int] { week == period ? counters : [:] }
    func count(_ key: String, by n: Int = 1) {
        guard prefs.countActivity, n > 0 else { return }
        if period != week { resetStats() }
        counters[key,default:0] += n
        UserDefaults.standard.set(counters,forKey:"counters")
        if page == .activity { objectWillChange.send() }
    }
    func resetStats() {
        objectWillChange.send()
        period = week
        counters = [:]
        UserDefaults.standard.set(period,forKey:"period")
        UserDefaults.standard.set(counters,forKey:"counters")
    }

    func start() {
        period = UserDefaults.standard.string(forKey:"period") ?? ""
        counters = UserDefaults.standard.dictionary(forKey:"counters") as? [String:Int] ?? [:]
        applyTheme()
        refreshShortcuts()
        hotkeys.onAction = { [weak self] a in self?.perform(a, keyboard: true) }
        hotkeys.onSetup = { [weak self] id in self?.openSetup(id) }
        access.onChange = { [weak self] in self?.schedule(0.045) }
        effects.action = { [weak self] a in self?.perform(a) }
        effects.select = { [weak self] id in self?.activate(id) }
        effects.close = { [weak self] id in
            guard let self, let w = self.windows[id] else { return }
            if !self.access.close(w) { self.effects.notice(L("这个窗口无法关闭", "This window has no close button")) }
            self.schedule(0.2)
        }
        effects.keyLabel = { [weak self] in self?.hotkeys.label($0) ?? "" }
        effects.drop = { [weak self] in self?.drop($0, at:$1, stack:true) }
        effects.sendTo = { [weak self] key in
            guard let self, let id = self.current, let target = self.screens.first(where: { $0.key == key }) else { return }
            self.transfer(id, target: target)
        }
        func observe(_ center: NotificationCenter, _ name: Notification.Name, _ f: @escaping (Manager) -> Void) {
            let t = center.addObserver(forName:name, object:nil, queue:.main) { [weak self] _ in
                if let self { f(self) }
            }
            tokens.append((center,t))
        }
        let ws = NSWorkspace.shared.notificationCenter
        observe(.default, NSApplication.didBecomeActiveNotification) { manager in
            manager.refresh()
            manager.schedule(0.25)
        }
        observe(.default, NSApplication.didChangeScreenParametersNotification) { $0.schedule(0.32) }
        observe(ws, NSWorkspace.activeSpaceDidChangeNotification) {
            $0.effects.hide()
            $0.roomAdvice.hide()
            $0.drag = nil
            $0.schedule(0.32)
        }
        for n in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            observe(ws,n) { $0.clearTemporaryModes() }
        }
        let lock = Notification.Name("com.apple.screenIsLocked")
        observe(DistributedNotificationCenter.default(),lock) { $0.clearTemporaryModes() }
        let timer = Timer(timeInterval:0.65,repeats:true) { [weak self] _ in
            guard let self else { return }
            if ProcessInfo.processInfo.systemUptime - self.lastRefresh >= 1.8 {
                self.refresh()
            } else if !self.trusted && self.recheckTrust() {
                self.refresh()
            }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode:.common)
        checkTimer = timer
        refresh()
    }
    func stop() {
        checkTimer?.invalidate()
        probe?.cancel()
        tokens.forEach { $0.0.removeObserver($0.1) }
        tokens.removeAll()
        access.stop()
        hotkeys.setAvailable(false)
        clearTemporaryModes()
        refreshTask?.cancel()
        stopMouse()
    }
    func clearTemporaryModes() {
        clean.removeAll()
        focused.removeAll()
        dim = false
        pendingSetup = nil
        switcher.cancel()
        veil.hide()
        effects.hide()
        roomAdvice.hide()
    }
    func refreshShortcuts() {
        hotkeys.updateSetups(Dictionary(uniqueKeysWithValues: prefs.setups.map { ($0.id,$0.name) }))
    }
    func applyTheme() {
        languageChoice = prefs.language
        NSApp.appearance = prefs.appearance == 0 ? nil : NSAppearance(named: prefs.appearance == 2 ? .darkAqua : .aqua)
        NSApp.applicationIconImage = appIcon(prefs.icon)
    }
    @discardableResult
    func finishWelcome() -> Bool {
        guard recheckTrust(report:true) else { refresh(); return false }
        pendingPermission = false
        ready = true
        UserDefaults.standard.set(true, forKey:"welcome.complete")
        prefs.enabled = true
        refresh()
        return trusted
    }
    func appName(_ bundle:String) -> String {
        if let w = windows.values.first(where: { $0.bundle == bundle }) { return w.app }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier:bundle) {
            return FileManager.default.displayName(atPath:url.path).replacingOccurrences(of:".app",with:"")
        }
        return bundle.components(separatedBy:".").last ?? bundle
    }

    func board(_ s: Display) -> Board { boards[s.context] ?? Board() }
    func schedule(_ after: Double = 0.02) {
        guard refreshTask == nil else { return }
        let t = DispatchWorkItem { [weak self] in
            self?.refreshTask = nil
            self?.refresh()
        }
        refreshTask = t
        DispatchQueue.main.asyncAfter(deadline:.now()+after, execute:t)
    }

    func refresh(force: Bool = false) {
        lastRefresh = ProcessInfo.processInfo.systemUptime
        recheckTrust()
        let sm = access.stageManager
        if sm != stage { stage = sm }
        let displays = Display.connected()
        if displays != screens {
            screens = displays
            clean = clean.filter { ctx, _ in displays.contains { $0.context == ctx } }
        }
        let avail = trusted && ready
        hotkeys.setTilingPaused(!running)
        if avail != registered {
            registered = avail
            hotkeys.setAvailable(avail)
        }
        if running != wasRunning {
            wasRunning = running
            if running {
                access.start()
                startMouse()
            } else {
                access.stop()
                stopMouse()
                clearTemporaryModes()
            }
        }
        defer { refreshStatus() }
        guard running, !checkingWindows, !switcher.isVisible, NSEvent.pressedMouseButtons & 1 == 0 else { return }
        if let pending = drag {
            // Global event monitors can miss a mouse-up over our own panel or
            // Mission Control. Only recover once the button is physically up.
            guard pending.canRecover(now:ProcessInfo.processInfo.systemUptime) else { return }
            drag = nil
            effects.highlight(nil,text:"")
            if pending.moved { finishDrag(pending,point:Display.mouse) }
        }
        let live = access.scan().filter { $0.bundle != WindowProbe.identifier }
        let stats = access.scanStats
        var result = TilingReport(matched:live.count,eligible:live.filter(\.eligible).count,
                                  failedReads:stats.readFailures,serverUnavailable:stats.serverUnavailable,
                                  denied:stats.apiDisabled)
        let fullScreen = access.fullScreenFrame.flatMap { screens.containing($0) }
        let prior = windows.mapValues { WindowFootprint(pid:$0.pid,frame:$0.frame) }
        let previous = current
        let oldIDs = ordered
        let oldBoards = boards
        let oldFrames = frames
        ordered = live.map(\.id)
        windows = Dictionary(live.map { ($0.id,$0) },uniquingKeysWith: { first,_ in first })
        let ids = Set(ordered)
        if access.fullScreenActive { current = nil }
        else if let id = access.focusedID, ids.contains(id) {
            current = id
            if recent.first != id { recent.removeAll { $0 == id }; recent.insert(id,at:0); recent = Array(recent.prefix(120)) }
        } else if let id = current, !ids.contains(id) {
            current = live.first?.id
        } else if current == nil { current = live.first?.id }
        if previous != current { hoverTask?.cancel(); hoverTarget = nil }
        // A terminated owner can no longer have a minimized or hidden window.
        // Drop stale manual exclusions when the server reuses a window number.
        for (id,w) in windows where manual.contains(id) && manualOwners[id] != w.pid {
            manual.remove(id)
            manualOwners[id] = nil
        }
        if force { lastAttempts.removeAll() }
        lastAttempts = lastAttempts.filter { ids.contains($0.key) }
        learning = learning.filter { ids.contains($0.key) }
        centered.formIntersection(ids)
        suspended = suspended.filter { Date().timeIntervalSince($0.value.date) < 86400 }
        var candidates = [String: [WID]]()
        for w in live.reversed() where w.eligible && !manual.contains(w.id) && !prefs.excluded.contains(w.bundle) {
            if prefs.rules.contains(where: { $0.bundle == w.bundle && $0.matches(w.title) }) { continue }
            guard let d = screens.containing(w.frame) else { continue }
            candidates[d.context,default:[]].append(w.id)
        }
        restoreSetup(candidates: &candidates)
        let footprints = windows.mapValues { WindowFootprint(pid:$0.pid,frame:$0.frame) }
        let minimums = windows.mapValues { prefs.learned[$0.bundle] ?? .zero }
        for d in screens {
            let before = board(d)
            let ctx = d.context
            var b = before
            let members = candidates[ctx] ?? []
            let changes = b.reconcile(members:members,display:d,prefs:prefs,old:prior,live:footprints,
                                      current:access.focusedID,previous:previous,recent:recent,suspended:&suspended)
            if pairRequest == ctx {
                let visible = clean[ctx]
                let front = members.reversed().filter { visible?.contains($0) ?? true }
                let behind = members.reversed().filter { visible?.contains($0) == false }
                b = Board.paired(frontToBack:front + behind,floatingOverflow:prefs.overflowFloat)
                pairRequest = nil
            }
            let new = Set(members).subtracting(before.ids).subtracting(changes.values)
            if let last = focused[ctx] {
                let id = changes[last] ?? last
                if b.index(id) == nil || !new.isEmpty || (id != current && current.flatMap(b.index) != nil) {
                    focused[ctx] = nil
                } else if last != id { focused[ctx] = id }
            }
            boards[ctx] = b
            if var showing = clean[ctx] {
                for (gone,replacement) in changes where showing.remove(gone) != nil { showing.insert(replacement) }
                showing.formUnion(new)
                if let id = access.focusedID { showing.insert(id) }
                showing = showing.filter { id in
                    guard let w = windows[id] else { return false }
                    return screens.containing(w.frame)?.key == d.key
                }
                if clean[ctx] != showing { clean[ctx] = showing }
            }
        }
        var tiles = [EffectTile]()
        var cleanVisible = [String:[WID]]()
        result.included = candidates.values.reduce(0) { $0 + $1.count }
        var nextNoRoom = Set<WID>()
        for d in screens {
            let ctx = d.context
            let b = board(d)
            let geometry = d.geometry(prefs)
            let normal = Placement(b,geometry:geometry,minimums:minimums)
            frames[ctx] = normal.slots
            let cleanIDs = clean[ctx]
            let shown = cleanIDs.map { b.presenting($0) } ?? b
            let plan = cleanIDs == nil ? normal : Placement(shown,geometry:geometry,minimums:minimums)
            let fitted = plan.groups
            result.cells += fitted.count
            let rects = plan.rects
            nextNoRoom.formUnion(plan.floating)
            if let cleanIDs {
                let allowed = Set(fitted.map(\.front)).union(cleanIDs.subtracting(shown.ids)).union(plan.floating)
                cleanVisible[d.key] = ordered.filter(allowed.contains)
            }
            if let id = focused[ctx], !fitted.contains(where: { $0.front == id }) { focused[ctx] = nil }
            for (i,st) in fitted.enumerated() where rects.indices.contains(i) {
                let group = st.visibleFirst.compactMap { windows[$0] }
                var rect = rects[i]
                let zoom = focused[ctx] == st.front
                if zoom { rect = geometry.frames(count:1).first ?? rect }
                for w in group {
                    centered.remove(w.id)
                    let goal = w.id == st.front ? rect : rects[i]
                    if position(w, frame:goal, area:d.area, result:&result) { result.placed += 1 }
                }
                if focused[ctx] == nil || zoom { tiles.append(EffectTile(frame:rect, windows:group, floating:false)) }
            }
            for id in shown.waiting + Array(plan.floating) where !centered.contains(id) && (cleanIDs?.contains(id) ?? true) {
                guard let w = windows[id] else { continue }
                center(w, on:d, preserveSize:nextNoRoom.contains(id))
                if !nextNoRoom.contains(id) { effects.notice(L("当前屏幕已满", "This screen is full")) }
            }
        }
        noRoom = nextNoRoom
        result.tooLarge = nextNoRoom.count
        result.denied = access.scanStats.apiDisabled
        if result != report { report = result }
        count("placed",by:result.placed)
        if let w = active, !tiles.contains(where: { $0.windows.contains(where: { $0.id == w.id }) }), w.eligible, !prefs.excluded.contains(w.bundle) {
            tiles.append(EffectTile(frame:w.frame,windows:[w],floating:true))
        }
        func table<T>(_ value:(Display)->T) -> [String:T] {
            Dictionary(screens.filter { $0.key != fullScreen?.key }.map { ($0.key,value($0)) },uniquingKeysWith:{ a,_ in a })
        }
        effects.room = table { max(0,$0.limit(prefs)-board($0).stacks.count) }
        effects.stackOnMove = prefs.transferStack
        effects.render(tiles:tiles,active:active,screens:table(\.area),names:table(\.name),
                       style:prefs.style,thickness:prefs.thickness,color:prefs.color,quick:prefs.quick,
                       dim:dim ? prefs.dimAmount : 0,blur:prefs.blur,clean:cleanVisible,background:prefs.background,
                       focus:focused.values.contains(where: { $0 == current }))
        roomAdvice.update(model:self)
        if previous != current || oldIDs != ordered || oldBoards != boards || frames != oldFrames { objectWillChange.send() }
        if force { effects.notice(result.detail) }
    }

    private func position(_ w: LiveWindow, frame: CGRect, area: CGRect, result:inout TilingReport) -> Bool {
        guard !frame.isEmpty, !frame.isNull else { return false }
        let f = w.frame
        let now = Date()
        if TilingReport.reached(f,frame) {
            result.aligned += 1
            lastAttempts[w.id] = nil
            learning[w.id] = nil
            return false
        }
        if let (goal,observed,time) = lastAttempts[w.id], frame == goal, observed == f {
            let delay = learning[w.id] == nil ? 12.0 : 0.48
            if now.timeIntervalSince(time) < delay { result.rejected += 1; return false }
        }
        guard let actual = access.place(w,frame:frame) else {
            result.rejected += 1
            // Missing AX responses are not evidence of a minimum size.
            learning[w.id] = nil
            return false
        }
        if !TilingReport.reached(actual,frame) { result.rejected += 1 }
        lastAttempts[w.id] = (frame,actual,now)
        let size = CGSize(width:actual.width > frame.width+12 && actual.width < area.width*0.94 ? actual.width : 0,
                          height:actual.height > frame.height+12 && actual.height < area.height*0.94 ? actual.height : 0)
        if size != .zero, !prefs.neverLearn.contains(w.bundle) {
            if let (prev,time) = learning[w.id], prev == size, now.timeIntervalSince(time) >= 0.45 {
                let old = prefs.learned[w.bundle] ?? .zero
                prefs.learned[w.bundle] = CGSize(width:max(old.width,size.width),height:max(old.height,size.height))
                learning[w.id] = nil
            } else {
                learning[w.id] = (size,now)
                DispatchQueue.main.asyncAfter(deadline:.now()+0.55) { [weak self] in self?.schedule() }
            }
        } else { learning[w.id] = nil }
        return TilingReport.reached(actual,frame)
    }

    func center(_ w: LiveWindow, on d: Display, preserveSize: Bool = false) {
        let a = d.area
        let original = prefs.learned[w.bundle] ?? .zero
        let width = min(a.width,max(preserveSize ? w.frame.width : a.width * 0.68,original.width))
        let height = min(a.height,max(preserveSize ? w.frame.height : a.height * 0.76,original.height))
        let rect = CGRect(x:a.midX-width/2,y:a.midY-height/2,width:width,height:height).integral
        _ = access.place(w,frame:rect)
        centered.insert(w.id)
    }
}
