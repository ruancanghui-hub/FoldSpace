import AppKit

struct DragSession {
    enum Intent: Equatable {
        case unchanged, restore, resize, transfer, swap, stack
    }

    let id: WID
    let initial: CGRect
    let screen: Display
    let origin: CGPoint
    let token = UUID()
    var lastEvent = ProcessInfo.processInfo.systemUptime
    func canRecover(now:TimeInterval) -> Bool { now - lastEvent > 0.20 }
    var moved = false
    var command = false
    var stack = false
    var released = false
    var lastResize: TimeInterval = 0
    var previousFrames: [CGRect]?

    var nearEdge: Bool { !initial.insetBy(dx:6,dy:6).contains(origin) }

    mutating func modifiers(_ flags: NSEvent.ModifierFlags) {
        command = flags.contains(.command)
        stack = command && flags.contains(.option)
    }

    // An edge resize may change the origin and the size simultaneously. A
    // title-bar drag can also change size when macOS snaps it against a display.
    func intent(frame: CGRect, destination: Display?, blocked: Bool) -> Intent {
        let resized = abs(frame.width-initial.width)>2 || abs(frame.height-initial.height)>2
        let moved = abs(frame.minX-initial.minX)>2 || abs(frame.minY-initial.minY)>2
        if resized && (nearEdge || !moved) { return .resize }
        guard moved else { return .unchanged }
        guard let destination else { return .restore }
        if command {
            guard !blocked else { return .restore }
            return stack ? .stack : .swap
        }
        return destination.key == screen.key ? .restore : .transfer
    }

    // The window ID supplied by the event resolves ambiguity at a shared
    // edge. With no ID, prefer the actual hit over a nearby resizing handle.
    static func hit(_ point: CGPoint, eventID: WID?, ordered: [WID], frame: (WID) -> CGRect?) -> WID? {
        if let eventID, eventID != 0, let f = frame(eventID), f.insetBy(dx:-6,dy:-6).contains(point) {
            return eventID
        }
        if let hit = ordered.first(where:{ frame($0)?.contains(point) == true }) { return hit }
        return ordered.first { frame($0)?.insetBy(dx:-6,dy:-6).contains(point) == true }
    }

    func splits(frame: CGRect, board: Board, slots: [CGRect], prefs: Preferences, minimums: [CGSize] = []) -> Splits? {
        guard let i = board.index(id), slots.indices.contains(i), slots.count == board.stacks.count,
              !slots[i].isEmpty, slots.contains(where:{ !$0.isEmpty && $0 != slots[i] }) else { return nil }
        return screen.geometry(prefs).resized(index:i,to:frame,frames:slots,minimums:minimums)
    }
}

extension Manager {
    func startMouse() {
        guard pointerMonitor == nil else { return }
        pointerMonitor = NSEvent.addGlobalMonitorForEvents(matching:[.mouseMoved,.leftMouseDown,.leftMouseDragged,.leftMouseUp,.flagsChanged]) { [weak self] e in
            self?.handleMouse(e)
        }
    }
    func stopMouse() {
        if let pointerMonitor { NSEvent.removeMonitor(pointerMonitor) }
        pointerMonitor = nil
        edgePreviewTask?.cancel()
        drag = nil
        hoverTask?.cancel()
        hoverTarget = nil
    }
    private func hoverCandidate(_ point: CGPoint) -> WID? {
        guard let id = ordered.first(where:{ windows[$0]?.frame.contains(point) == true }),
              id != current, !noRoom.contains(id),
              let d = screens.first(where:{ board($0).fronts.contains(id) }),
              clean[d.context]?.contains(id) != false else { return nil }
        return id
    }
    func handleMouse(_ e:NSEvent) {
        guard running, !checkingWindows else { return }
        if e.type == .mouseMoved && (!prefs.hover || switcher.isVisible || effects.isInteracting || NSApp.isActive) { return }
        if e.type == .flagsChanged && (drag?.moved != true || drag?.released == true) { return }
        // Modifier-only events can carry a synthetic origin. For pointer
        // events use the captured location, not a later position in the queue.
        let point = e.type == .flagsChanged ? Display.mouse : (e.cgEvent?.location ?? Display.mouse)
        switch e.type {
        case .mouseMoved:
            guard NSEvent.pressedMouseButtons == 0,drag == nil else { return }
            let target = hoverCandidate(point)
            guard target != hoverTarget else { return }
            hoverTask?.cancel()
            hoverTarget = target
            guard let target else { return }
            let start = ProcessInfo.processInfo.systemUptime
            let task = DispatchWorkItem { [weak self] in
                guard let self, self.hoverTarget == target else { return }
                // If typing interrupted the dwell, require another pointer
                // movement but allow it to occur within the very same window.
                self.hoverTarget = nil
                guard self.prefs.hover,self.running,!self.checkingWindows,self.drag == nil,
                      !self.switcher.isVisible,!self.effects.isInteracting,!NSApp.isActive,
                      NSEvent.pressedMouseButtons == 0, self.hoverCandidate(Display.mouse) == target,
                      CGEventSource.secondsSinceLastEventType(.combinedSessionState,eventType:.keyDown) >
                        ProcessInfo.processInfo.systemUptime - start else { return }
                self.activate(target)
            }
            hoverTask = task
            DispatchQueue.main.asyncAfter(deadline:.now()+0.26,execute:task)
        case .leftMouseDown:
            hoverTask?.cancel()
            hoverTarget = nil
            drag = nil
            guard !switcher.isVisible else { return }
            let eventID = e.cgEvent.map { WID(clamping:$0.getIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent)) }
            guard let id = DragSession.hit(point,eventID:eventID,ordered:ordered,frame:{ windows[$0]?.frame }),
                  let w = windows[id], !noRoom.contains(id),
                  let d = screens.first(where: { board($0).index(id) != nil }),
                  clean[d.context]?.contains(id) != false else { return }
            drag = DragSession(id:id,initial:w.frame,screen:d,origin:point)
        case .leftMouseDragged, .flagsChanged:
            guard var session = drag, !session.released,
                  session.moved || hypot(session.origin.x-point.x,session.origin.y-point.y) > 4 else { return }
            if !session.moved { edgePreviewTask?.cancel() }
            session.lastEvent = ProcessInfo.processInfo.systemUptime
            session.moved = true
            session.modifiers(e.modifierFlags)
            if session.nearEdge && e.type == .leftMouseDragged {
                resizeNeighbors(&session)
            }
            drag = session
            if session.command, !session.nearEdge, let d = screens.at(point),
               let a = frames[d.context],let i = a.firstIndex(where:{ $0.contains(point) }),
               board(d).index(session.id) != i, !blockedDrop(session.id,at:point,on:d) {
                effects.highlight(a[i],text:session.stack ? L("加入堆叠","Add to stack") : L("交换窗口","Swap windows"))
            } else { effects.highlight(nil,text:"") }
        case .leftMouseUp:
            effects.highlight(nil,text:"")
            guard var session = drag, session.moved else { drag = nil; schedule(0.09); return }
            session.lastEvent = ProcessInfo.processInfo.systemUptime
            session.modifiers(e.modifierFlags)
            session.released = true
            drag = session
            // Wait for the owner's final AX frame, keeping the release flags
            // even if the user releases Command in the meantime.
            DispatchQueue.main.asyncAfter(deadline:.now()+0.075) { [weak self] in
                guard let self,self.running,self.drag?.token == session.token else { return }
                self.drag = nil
                guard !self.checkingWindows else { return }
                self.finishDrag(session,point:point)
            }
        default: break
        }
    }

    private func blockedDrop(_ id: WID, at point: CGPoint, on d: Display) -> Bool {
        guard let other = ordered.first(where:{ $0 != id && windows[$0]?.frame.contains(point) == true }) else { return false }
        return board(d).index(other) == nil || noRoom.contains(other) || clean[d.context]?.contains(other) == false
    }

    // While the user owns the dragged edge, update the other visible panes
    // only. Use the actual AX frame, so an app's minimum size constrains the
    // resize. Commit the final split and resize hidden stack members on release.
    private func resizeNeighbors(_ session: inout DragSession) {
        let d = session.screen
        let b = board(d)
        guard session.lastEvent - session.lastResize > 1.0/24, b.stacks.count > 1,
              focused[d.context] == nil, clean[d.context] == nil,
              let window = windows[session.id], let slots = frames[d.context] else { return }
        session.lastResize = session.lastEvent
        let minima = minimums(for:b)
        guard minima.count == slots.count, let actual = access.currentFrame(window),
              session.intent(frame:actual,destination:d,blocked:false) == .resize,
              let cuts = session.splits(frame:actual,board:b,slots:slots,prefs:prefs,minimums:minima) else { return }
        var p = prefs
        p.plans[d.context,default:ScreenPlan()].splits = cuts
        let visible = slots.indices.filter { !slots[$0].isEmpty }
        let next = d.geometry(p).frames(count:visible.count,minimums:visible.map { minima[$0] })
        guard next.count == visible.count else { return }
        let old = session.previousFrames ?? slots
        var updated = slots
        for (offset,i) in visible.enumerated() {
            updated[i] = next[offset]
            let id = b.stacks[i].front
            guard id != session.id, !noRoom.contains(id), let other = windows[id],
                  old.indices.contains(i), old[i] != updated[i] else { continue }
            _ = access.place(other,frame:updated[i])
        }
        session.previousFrames = updated
    }

    func finishDrag(_ s: DragSession,point: CGPoint) {
        defer { schedule() }
        guard let window = access.scan().first(where:{ $0.id == s.id }),
              screens.contains(where:{ $0.context == s.screen.context }) else { return }
        let f = window.frame
        let d = s.screen
        let target = screens.at(point)
        let blocked = target.map { destination in
            if destination.key == d.key {
                // Avoid reassigning a straddling window when a modified drag
                // finishes on its own tile or in the gap between two tiles.
                guard let j = frames[d.context]?.firstIndex(where:{ $0.contains(point) }),
                      j != board(d).index(s.id) else { return true }
            }
            return blockedDrop(s.id,at:point,on:destination)
        } ?? true
        let action = s.intent(frame:f,destination:target,blocked:blocked)
        guard action != .unchanged else { return }
        count("mouse")
        switch action {
        case .swap, .stack, .transfer:
            focused[d.context] = nil
            drop(s.id,at:point,stack:action == .stack,plain:action == .transfer)
        case .restore:
            // A window may straddle both screens with the pointer still on
            // the source. Restore it before a scan can claim it for the other.
            _ = access.place(window,frame:s.initial)
        case .resize:
            guard focused[d.context] == nil, clean[d.context] == nil,
                  let slots = frames[d.context],
                  let splits = s.splits(frame:f,board:board(d),slots:slots,prefs:prefs,minimums:minimums(for:board(d))) else { return }
            if var minSize = prefs.learned[window.bundle] {
                minSize.width = min(minSize.width,f.width)
                minSize.height = min(minSize.height,f.height)
                prefs.learned[window.bundle] = minSize
            }
            if splits != d.plan(prefs).splits {
                prefs.plans[d.context,default:ScreenPlan()].splits = splits
            }
        case .unchanged: break
        }
    }

    func previewEdges(_ screenKey: String) {
        guard let d = screens.first(where:{ $0.key == screenKey }) ?? display else { return }
        let a = d.area
        let e = prefs.edges[prefs.sameEdges ? "all" : d.key] ?? Edges()
        let inner = CGRect(x:a.minX+e.left,y:a.minY+e.top,width:max(1,a.width-e.left-e.right),height:max(1,a.height-e.top-e.bottom))
        effects.previewEdges(area:a, inner:inner)
        edgePreviewTask?.cancel()
        let task = DispatchWorkItem { [weak self] in self?.effects.highlight(nil,text:"") }
        edgePreviewTask = task
        DispatchQueue.main.asyncAfter(deadline:.now()+0.8,execute:task)
    }
}
