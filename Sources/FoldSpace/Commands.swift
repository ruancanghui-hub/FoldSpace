import AppKit

extension Manager {
    func perform(_ action: Action, keyboard: Bool = false) {
        guard !checkingWindows else { return }
        if switcher.isVisible {
            let codes: [Action:UInt16] = [.left:123,.right:124,.down:125,.up:126]
            if let code = codes[action] { switcher.move(keyCode:code); return }
            if action != .tab && action != .tabBack { switcher.cancel() }
        }
        if action == .toggle {
            setTilingEnabled(!tilingEnabled)
            return
        }
        if action == .cheat { hotkeys.showCheatSheet(); return }
        if action == .retile && !tilingEnabled {
            setTilingEnabled(true)
            if !tilingEnabled { return }
        }
        guard running else {
            if !trusted || !ready { showAccess() }
            else { effects.notice(stage ? L("台前调度已开启","Stage Manager is on") : L("自动平铺已暂停","Tiling is paused")) }
            return
        }
        count(keyboard ? "keyboard" : "mouse")
        count(action.rawValue)
        if action == .tab || action == .tabBack {
            switcher.cycle(windows:ordered.compactMap { windows[$0] },minimized:switcher.isVisible ? [] : access.minimized(),
                           recent:recent,active:current,modifiers:hotkeys.tabModifiers,backward:action == .tabBack) { [weak self] w in
                self?.access.activate(w)
                self?.schedule(0.15)
            }
            return
        }
        if keyboard && access.fullScreenActive && action != .dim { return }
        let pointerScreen = action == .clean && access.focusedID == nil && keyboard ? screens.at(Display.mouse) : nil
        guard let d = pointerScreen ?? (keyboard ? frontScreen : display) else { return }
        let ctx = d.context
        let b = board(d)
        let rects = frames[ctx] ?? []
        let g = d.geometry(prefs)
        let id = current
        let index = id.flatMap(b.index)
        let layoutMap: [Action:Layout] = [.grid:.grid,.columns:.columns,.rows:.rows,.side:.side]
        if let layout = layoutMap[action] {
            choose(d,layout:layout)
            return
        }
        if action.rawValue.hasPrefix("count"),let n = Int(action.rawValue.suffix(1)) {
            choose(d,count:n)
            return
        }
        switch action {
        case .retile: refresh(force:true); return
        case .reset:
            focused[ctx] = nil
            prefs.plans[ctx,default:ScreenPlan()].splits = Splits()
            effects.notice(L("已重置尺寸","Sizes reset"))
        case .dim: dim.toggle()
        case .clean:
            if clean[ctx] != nil { clean[ctx] = nil }
            else {
                let visible = (keyboard && access.focusedID == nil ? nil : active).flatMap { screens.containing($0.frame)?.key == d.key ? $0.id : nil }
                clean[ctx] = Set([visible].compactMap { $0 })
            }
            focused[ctx] = nil
        case .next, .previous:
            guard !b.stacks.isEmpty else { return }
            let delta = action == .next ? 1 : -1
            activate(b.fronts[((index ?? (delta > 0 ? -1 : 0)) + delta + b.stacks.count) % b.stacks.count])
        case .stackNext, .stackPrevious:
            guard let i = index, b.stacks[i].ids.count > 1 else { return }
            let list = b.stacks[i].visibleFirst
            activate(list[action == .stackNext ? 1 : list.count-1])
        case .primary:
            if let id, let first = b.fronts.first { exchange(id, first) }
        case .focus:
            if let id, index != nil, !noRoom.contains(id) {
                focused[ctx] = focused[ctx] == id ? nil : id
                activate(id)
            }
        case .float:
            guard let w = active, w.eligible else { return }
            if prefs.excluded.contains(w.bundle) || prefs.rules.contains(where: { $0.bundle == w.bundle && $0.matches(w.title) }) {
                showSettings(.apps)
                return
            }
            if manual.remove(w.id) == nil {
                manual.insert(w.id)
                manualOwners[w.id] = w.pid
                focused[ctx] = nil
                center(w,on:d)
                activate(w.id)
            } else {
                manualOwners[w.id] = nil
                suspended.removeValue(forKey:w.id)
                centered.remove(w.id)
            }
        case .alwaysFloat: if let w = active { confirmRule(w) }
        case .grow, .shrink:
            guard let i = index, rects.indices.contains(i), !rects[i].isNull else { return }
            let next = g.stepped(index:i,by:action == .grow ? 40 : -40,frames:rects,minimums:minimums(for:b))
            let prev = d.plan(prefs).splits
            if next == prev {
                NSSound.beep()
                effects.notice(action == .grow ? L("已达最大尺寸","Maximum size") : L("已达最小尺寸","Minimum size"))
            }
            prefs.plans[ctx,default:ScreenPlan()].splits = next
        case .left,.right,.up,.down:
            guard let id, let i = index,rects.indices.contains(i),!rects[i].isNull else { return }
            let directions: [Action: Direction] = [.left:.left,.right:.right,.up:.up,.down:.down]
            guard let dir = directions[action] else { return }
            if let j = Geometry.neighbor(of:i,in:rects,direction:dir), b.stacks.indices.contains(j) {
                exchange(id,b.stacks[j].front)
            } else if let j = Geometry.neighbor(of:screens.firstIndex(of:d) ?? 0,in:screens.map(\.bounds),direction:dir) {
                let x = dir == .right ? screens[j].area.minX : dir == .left ? screens[j].area.maxX : rects[i].midX
                let y = dir == .down ? screens[j].area.minY : dir == .up ? screens[j].area.maxY : rects[i].midY
                transfer(id,target:screens[j],point:CGPoint(x:x,y:y))
            }
        default: break
        }
        schedule()
    }

    func minimums(for board: Board) -> [CGSize] {
        board.stacks.map { st in
            st.ids.reduce(CGSize.zero) { size,key in
                let m = prefs.learned[windows[key]?.bundle ?? ""] ?? .zero
                return CGSize(width:max(m.width,size.width),height:max(m.height,size.height))
            }
        }
    }

    func choose(_ d: Display, layout: Layout? = nil, count: Int? = nil) {
        pairRequest = nil
        var plan = prefs.plans[d.context] ?? ScreenPlan()
        if let layout { plan.layout = (d.portrait && layout == .columns) ? .rows : layout }
        if let count { plan.count = min(d.geometry(prefs).capacity,max(1,count)) }
        focused[d.context] = nil
        prefs.plans[d.context] = plan
        if running { effects.notice((d.plan(prefs).layout ?? prefs.layout).name + " · " + String(d.limit(prefs))) }
        schedule()
    }

    func confirmRule(_ w: LiveWindow) {
        let prefix = w.title.split(whereSeparator: \.isWhitespace).prefix(2).joined(separator:" ")
        guard !prefix.isEmpty else { effects.notice(L("没有可匹配的窗口标题","Window has no title")); return }
        if prefs.rules.contains(where: { $0.bundle == w.bundle && $0.matches(w.title) }) {
            effects.notice(L("已设为始终悬浮","Already floats every time"))
            return
        }
        let alert = NSAlert()
        alert.messageText = L("始终悬浮这类窗口？","Always float similar windows?")
        alert.informativeText = w.app + " · “" + prefix + "”\n\n" + L("会在本机保存上面的标题前缀。此应用中以它开头的窗口将不再参与平铺。","Save this title prefix locally and skip matching windows in this app.")
        alert.addButton(withTitle:L("始终悬浮","Always float"))
        alert.addButton(withTitle:L("取消","Cancel"))
        NSApp.activate(ignoringOtherApps:true)
        let timeout = Timer(timeInterval:12,repeats:false) { [weak alert] _ in
            if let alert, NSApp.modalWindow == alert.window { NSApp.abortModal() }
        }
        RunLoop.main.add(timeout, forMode:.modalPanel)
        defer { timeout.invalidate() }
        if alert.runModal() == .alertFirstButtonReturn {
            prefs.rules.append(FloatRule(bundle:w.bundle,prefix:prefix))
        }
        activate(w.id)
    }

    func activate(_ id: WID) {
        guard let w = windows[id] else { return }
        access.activate(w)
        for d in screens {
            if let i = board(d).index(id) { boards[d.context]?.stacks[i].front = id }
        }
        schedule(0.08)
    }
    func exchange(_ a: WID, _ b: WID) {
        guard a != b, let s = screens.first(where:{ board($0).index(a) != nil }),
              let t = screens.first(where:{ board($0).index(b) != nil }) else { return }
        focused[s.context] = nil
        focused[t.context] = nil
        if s == t { boards[s.context]?.swap(a,b) }
        else if let i = board(s).index(a), let j = board(t).index(b),let wa = windows[a],let wb = windows[b] {
            let origin = frames[s.context].flatMap { $0.indices.contains(i) ? $0[i] : nil } ?? wa.frame
            let dest = frames[t.context].flatMap { $0.indices.contains(j) ? $0[j] : nil } ?? wb.frame
            guard !origin.isNull, !dest.isNull else { return }
            boards[s.context]?.replace(a,with:b,at:i)
            boards[t.context]?.replace(b,with:a,at:j)
            _ = access.place(wa,frame:dest)
            _ = access.place(wb,frame:origin)
        }
        activate(a)
        objectWillChange.send()
        schedule()
    }

    func transfer(_ id: WID, target d: Display, point: CGPoint? = nil, stacking: Bool = false, explicitSwap: Bool = false, plain: Bool = false) {
        guard let w = windows[id], w.eligible else { return }
        if manual.contains(id) || noRoom.contains(id) || screens.contains(where:{board($0).waiting.contains(id)}) {
            // Moving a floating window should not swap away a tiled window.
            let area = d.area
            let width = min(w.frame.width,area.width), height = min(w.frame.height,area.height)
            let goal = CGRect(x:area.midX-width/2,y:area.midY-height/2,width:width,height:height).integral
            if let actual = access.place(w,frame:goal), screens.containing(actual)?.key == d.key {
                activate(id)
                schedule(0.1)
            } else { effects.notice(L("目标屏幕空间不足","Not enough room on that display")) }
            return
        }
        guard let from = screens.first(where:{ board($0).index(id) != nil }), from.key != d.key else { return }
        let b = board(d)
        let rects = frames[d.context] ?? []
        let p = point ?? CGPoint(x:d.area.midX,y:d.area.midY)
        let j = rects.firstIndex { $0.contains(p) } ?? rects.indices.filter { !rects[$0].isNull }.min {
            hypot(rects[$0].midX-p.x,rects[$0].midY-p.y) < hypot(rects[$1].midX-p.x,rects[$1].midY-p.y)
        }
        let full = b.stacks.count >= d.limit(prefs)
        if full && plain { schedule(); return }
        if let j, b.stacks.indices.contains(j), explicitSwap || (full && !prefs.transferStack && !stacking) {
            exchange(id,b.stacks[j].front)
            return
        }
        var new = b
        if let j, new.stacks.indices.contains(j), (stacking || full) { new.insert(id,into:j,automatic:!stacking) }
        else { new.stacks.append(Stack(id)) }
        let sizes = minimums(for:new)
        let planned = d.geometry(prefs).frames(count:new.stacks.count,minimums:sizes)
        guard let at = new.index(id), planned.indices.contains(at) else {
            effects.notice(w.app + " · " + L("目标屏幕空间不足","Not enough room on that display"))
            schedule()
            return
        }
        guard let actual = access.place(w,frame:planned[at]), screens.containing(actual)?.key == d.key else {
            effects.notice(L("目标屏幕空间不足","Not enough room on that display"))
            schedule()
            return
        }
        boards[from.context]?.remove(id,mru:recent)
        boards[d.context] = new
        focused[from.context] = nil
        activate(id)
        objectWillChange.send()
    }

    func drop(_ id: WID, at p: CGPoint, stack: Bool, plain: Bool = false) {
        guard let target = screens.at(p), let source = screens.first(where:{ board($0).index(id) != nil }) else { schedule(); return }
        let rects = frames[target.context] ?? []
        let index = rects.firstIndex { $0.contains(p) }
        if target != source {
            if plain && board(target).stacks.count >= target.limit(prefs) {
                if let i = board(source).index(id), let slots = frames[source.context], slots.indices.contains(i), !slots[i].isNull, let w = windows[id] {
                    _ = access.place(w,frame:slots[i])
                }
                effects.notice(L("目标屏幕已满","That display is full"))
            } else {
                transfer(id,target:target,point:p,stacking:stack,explicitSwap:!stack && !plain && index != nil,plain:plain)
                if board(source).index(id) != nil, let i = board(source).index(id), let slots = frames[source.context], slots.indices.contains(i), !slots[i].isNull, let w = windows[id] {
                    _ = access.place(w,frame:slots[i])
                }
            }
        } else if !plain,let j = index,board(target).stacks.indices.contains(j) {
            let other = board(target).stacks[j].front
            if stack,board(target).index(id) != j {
                var b = board(target)
                b.remove(id,mru:recent)
                if let i = b.index(other) {
                    b.insert(id,into:i)
                    boards[target.context] = b
                    activate(id)
                    objectWillChange.send()
                }
            } else if !stack { exchange(id,other) }
        }
        schedule()
    }
}
