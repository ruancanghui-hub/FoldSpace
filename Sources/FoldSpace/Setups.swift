import AppKit
import SwiftUI

struct PendingSetup {
    let saved: Arrangement
    let requested: [String]
    let initiallyVisible: Set<pid_t>
    let alreadyRunning: Set<String>
    let started = Date()
    var checkedRunning = false
    var order: [WID] = []
    var placed: Set<WID> = []
    var warned = false
}

/// Resolve everything before changing the desktop. A setup records apps, never
/// documents, so matching consumes each eligible window once in stable order.
struct SetupPlan {
    var boards = [String: Board]()
    var plans = [String: ScreenPlan]()
    var assigned = Set<WID>()
    var firstID: WID?
    var missing: [String] = []

    static func requests(_ saved: Arrangement, excluding: Set<String>) -> [String] {
        var seen = excluding
        return saved.scenes.flatMap { $0.apps.flatMap { $0 } }.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    // Restore only as many minimized windows as the setup still needs. A running
    // app may already have one visible window and a second one in the Dock.
    static func missingSlots(_ saved: Arrangement, requested: Set<String>, visible: [String]) -> [String:Int] {
        var required = [String:Int]()
        for tile in saved.scenes.flatMap(\.apps) {
            for app in tile where requested.contains(app) { required[app, default: 0] += 1 }
        }
        for app in visible where (required[app] ?? 0) > 0 { required[app, default: 0] -= 1 }
        return required.filter { $0.value > 0 }
    }

    // Compare the arrangement after applying the same disconnected-display
    // fallback as restoration. Cycling a stack or dragging a divider is harmless.
    static func matches(_ saved: Arrangement, current: Arrangement, screens: [Display], prefs: Preferences) -> Bool {
        let applications = saved.scenes.flatMap { $0.apps.joined() }
        let slots = applications.enumerated().map { (WID($0.offset), $0.element) }
        let plan = SetupPlan(saved, screens: screens, prefs: prefs, windows: slots)
        guard !plan.boards.isEmpty, plan.boards.count == current.scenes.count else { return false }
        return current.scenes.allSatisfy { scene in
            guard let display = screens.first(where: { $0.key == scene.screen }),
                  let expected = plan.boards[display.context] else { return false }
            let target = plan.plans[display.context] ?? display.plan(prefs)
            let apps = expected.stacks.map { stack in stack.ids.map { applications[Int($0)] }.sorted() }
            return target.layout == scene.plan.layout && target.count == scene.plan.count &&
                apps == scene.apps.map { $0.sorted() }
        }
    }

    init(_ saved: Arrangement, screens: [Display], prefs: Preferences, windows: [(WID, String)]) {
        let requested = Self.requests(saved, excluding: prefs.excluded)
        guard let main = screens.first else { missing = requested; return }
        var pool = [String: [WID]]()
        var seen = Set<WID>()
        for (id, bundle) in windows where !prefs.excluded.contains(bundle) && seen.insert(id).inserted {
            pool[bundle, default: []].append(id)
        }

        let scenes = saved.scenes.filter { scene in
            scene.apps.joined().contains { !prefs.excluded.contains($0) }
        }
        // Reserve every exact match before allocating replacement screens. A
        // missing display might appear before the main display in saved order.
        let reserved = Set(scenes.map(\.screen))
        var free = screens.filter { !reserved.contains($0.key) }
        var bindings = [(Arrangement.Scene, Display)]()
        var overflow = [Arrangement.Scene]()
        for scene in scenes {
            if let screen = screens.first(where: { $0.key == scene.screen }) {
                bindings.append((scene, screen))
            } else if !free.isEmpty {
                bindings.append((scene, free.removeFirst()))
            } else {
                overflow.append(scene)
            }
        }
        var local = prefs
        func consume(_ tile: [String]) -> [WID] {
            tile.compactMap { bundle in
                guard pool[bundle]?.isEmpty == false else { return nil }
                return pool[bundle]?.removeFirst()
            }
        }
        for (scene, screen) in bindings {
            let ctx = screen.context
            if plans[ctx] == nil {
                var plan = scene.plan
                if screen.portrait && plan.layout == .columns { plan.layout = .rows }
                plans[ctx] = plan
                local.plans[ctx] = plan
            }
            var board = boards[ctx] ?? Board()
            board.limit = screen.limit(local)
            for tile in scene.apps {
                let ids = consume(tile)
                guard let first = ids.first else { continue }
                if board.stacks.count < board.limit {
                    board.stacks.append(Stack(ids, front: first))
                } else {
                    board.stacks[board.stacks.count - 1].ids += ids
                }
            }
            if !board.stacks.isEmpty { boards[ctx] = board }
        }
        // A disconnected screen without a spare belongs behind the main
        // screen's final tile, even if the main screen has spare capacity.
        for scene in overflow {
            var board = boards[main.context] ?? Board()
            board.limit = main.limit(local)
            let ids = scene.apps.flatMap(consume)
            guard let first = ids.first else { continue }
            if board.stacks.isEmpty { board.stacks.append(Stack(ids, front: first)) }
            else { board.stacks[board.stacks.count - 1].ids += ids }
            boards[main.context] = board
        }
        for d in screens {
            guard let board = boards[d.context], !d.geometry(local).frames(count: board.stacks.count).isEmpty else {
                boards[d.context] = nil
                plans[d.context] = nil
                continue
            }
            firstID = firstID ?? board.fronts.first
            assigned.formUnion(board.ids)
        }
        let placedBundles = Set(windows.compactMap { assigned.contains($0.0) ? $0.1 : nil })
        missing = requested.filter { !placedBundles.contains($0) }
    }
}

extension Manager {
    func capture(name:String) -> Arrangement {
        let scenes = screens.compactMap { d -> Arrangement.Scene? in
            let apps = board(d).stacks.map { stack in
                stack.visibleFirst.compactMap { windows[$0]?.bundle }
            }.filter { !$0.isEmpty }
            guard !apps.isEmpty else { return nil }
            return Arrangement.Scene(screen:d.key,name:d.name,plan:d.plan(prefs),apps:apps)
        }
        return Arrangement(name:name,scenes:scenes)
    }
    func unchanged(_ saved:Arrangement) -> Bool {
        SetupPlan.matches(saved, current:capture(name:""), screens:screens, prefs:prefs)
    }
    var suggestSavingSetup: Bool {
        guard running, pendingSetup == nil else { return false }
        let now = capture(name:"")
        return now.bundles.count >= 2 && !prefs.setups.contains {
            SetupPlan.matches($0, current:now, screens:screens, prefs:prefs)
        }
    }
    func openSetup(_ id: String) {
        guard running, let saved = prefs.setups.first(where: { $0.id == id }), !screens.isEmpty else { return }
        let workspace = NSWorkspace.shared
        let apps = workspace.runningApplications.filter { $0.activationPolicy == .regular && $0.processIdentifier != getpid() }
        let runningBundles = Set(apps.compactMap(\.bundleIdentifier))
        let requested = SetupPlan.requests(saved, excluding: prefs.excluded).filter {
            $0 != Bundle.main.bundleIdentifier &&
            (runningBundles.contains($0) || workspace.urlForApplication(withBundleIdentifier: $0) != nil)
        }
        guard !requested.isEmpty else {
            effects.notice(L("找不到场景中的应用", "No apps from this setup were found"))
            return
        }
        closeMenu()
        switcher.cancel()
        let visible = Set(apps.filter { !$0.isHidden }.map(\.processIdentifier))
        pendingSetup = PendingSetup(saved: saved, requested: requested, initiallyVisible: visible,
                                    alreadyRunning: runningBundles.intersection(requested))
        veil.show(name: saved.name)
        for app in apps where app.isHidden && requested.contains(app.bundleIdentifier ?? "") {
            app.unhide()
        }
        for bundle in requested where !runningBundles.contains(bundle) { requestSetupApp(bundle) }
        schedule(0.22)
    }

    private func requestSetupApp(_ bundle: String) {
        let workspace = NSWorkspace.shared
        guard let url = workspace.urlForApplication(withBundleIdentifier: bundle) else { return }
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = false
        workspace.openApplication(at: url, configuration: cfg) { [weak self] _, _ in
            DispatchQueue.main.async { self?.schedule(0.12) }
        }
    }

    private func restoreMinimized(_ pending: PendingSetup, eligible: Set<WID>) {
        let visible = eligible.compactMap { windows[$0]?.bundle }
        let needed = SetupPlan.missingSlots(pending.saved,
            requested: pending.alreadyRunning.subtracting(prefs.excluded), visible: visible)
        guard !needed.isEmpty else { return }
        let minimized = access.minimized()
        for bundle in pending.requested {
            guard let slots = needed[bundle] else { continue }
            let existing = minimized.filter { $0.bundle == bundle }
            if existing.isEmpty {
                // A running app with no window can be asked to reopen once.
                if !windows.values.contains(where: { $0.bundle == bundle }) { requestSetupApp(bundle) }
                continue
            }
            let allowed = existing.filter { w in
                !manual.contains(w.id) && !prefs.rules.contains { $0.bundle == bundle && $0.matches(w.title) }
            }
            for w in allowed.prefix(slots) { access.activate(w) }
        }
    }

    func restoreSetup(candidates: inout [String: [WID]]) {
        guard var pending = pendingSetup else { return }
        let elapsed = Date().timeIntervalSince(pending.started)
        guard !screens.isEmpty, elapsed <= 180, prefs.setups.contains(where: { $0.id == pending.saved.id }) else {
            veil.hide()
            pendingSetup = nil
            return
        }
        let eligible = Set(candidates.values.joined())
        if !pending.checkedRunning && elapsed >= 0.15 {
            pending.checkedRunning = true
            restoreMinimized(pending, eligible: eligible)
        }
        // Reuse the manager's eligibility filter. This includes manual floats,
        // excluded bundles, window-specific float rules and non-resizable windows.
        let available = ordered.filter { eligible.contains($0) && pending.requested.contains(windows[$0]?.bundle ?? "") }
        pending.order.removeAll { !available.contains($0) }
        pending.order += available.filter { !pending.order.contains($0) }
        let pool = pending.order.compactMap { id in windows[id].map { (id, $0.bundle) } }
        let plan = SetupPlan(pending.saved, screens: screens, prefs: prefs, windows: pool)
        let missing = plan.missing.filter(pending.requested.contains)
        if !missing.isEmpty && elapsed >= 60 && !pending.warned {
            pending.warned = true
            effects.notice(L("未打开窗口", "No window yet") + " · " + missing.map(appName).joined(separator: ", "))
        }
        pendingSetup = pending
        guard let first = plan.firstID else { return }

        let initial = pending.placed.isEmpty
        if initial || !plan.assigned.isSubset(of: pending.placed) {
            if initial {
                // Until a requested window is actually usable, leave the user's
                // other windows alone. Never hide an app newly opened while waiting.
                focused.removeAll()
                clean.removeAll()
                lastSetup = pending.saved.id
                if elapsed < 20 {
                    let protected = Set(windows.values.filter { !eligible.contains($0.id) }.map(\.pid))
                    let keep = pending.saved.bundles.union(prefs.excluded)
                    var hidden = Set<pid_t>()
                    for app in NSWorkspace.shared.runningApplications {
                        let pid = app.processIdentifier
                        guard pending.initiallyVisible.contains(pid), !protected.contains(pid),
                              app.activationPolicy == .regular, !app.isHidden, pid != getpid(),
                              let bundle = app.bundleIdentifier, !keep.contains(bundle) else { continue }
                        if app.hide() { hidden.insert(pid) }
                    }
                    for ctx in Array(candidates.keys) {
                        candidates[ctx]?.removeAll { id in windows[id].map { hidden.contains($0.pid) } ?? false }
                    }
                }
            }
            prefs.plans.merge(plan.plans) { _, saved in saved }
            for ctx in Array(candidates.keys) { candidates[ctx]?.removeAll(where: plan.assigned.contains) }
            for id in plan.assigned { suspended[id] = nil }
            for d in screens {
                let ctx = d.context
                guard var board = plan.boards[ctx] else { continue }
                // Keep extra windows in the layout without letting "new windows
                // become primary" displace an explicitly saved slot.
                let extras = candidates[ctx] ?? []
                for id in extras {
                    if board.stacks.count < board.limit { board.stacks.append(Stack(id)) }
                    else if prefs.overflowFloat { board.waiting.append(id) }
                    else { board.insert(id, into: board.stacks.count - 1, show: false) }
                }
                boards[ctx] = board
                candidates[ctx] = board.ids
                // Manager.refresh positions the whole board immediately after
                // this callback, including any windows that need to cross screens.
            }
            pending.placed = plan.assigned
            pendingSetup = pending
        }
        guard missing.isEmpty else { return }
        // Give an app restoring multiple windows a brief chance to fill more
        // slots. A single surviving window still constitutes a usable setup.
        let slots = pending.saved.scenes.flatMap { $0.apps.joined() }.filter(pending.requested.contains).count
        let grace: TimeInterval = plan.assigned.count < slots ? 1.5 : 0.55
        if elapsed < grace {
            schedule(max(0.05, grace - elapsed))
            return
        }
        pendingSetup = nil
        activate(first)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self, self.pendingSetup == nil, self.lastSetup == pending.saved.id else { return }
            self.veil.hide()
            NSSound(named: "Pop")?.play()
        }
    }
}

struct SetupView: View {
    @ObservedObject var model: Manager
    var spotlight: Bool = false
    @State private var name = ""
    @State private var renaming: String?
    @State private var editingShortcut: String?
    @FocusState private var editingName: Bool
    @State private var deleting: Arrangement?
    @State private var replacing: Arrangement?
    private var trimmed: String { name.trimmingCharacters(in:.whitespacesAndNewlines) }
    private var canSave: Bool { !trimmed.isEmpty && (renaming != nil || (model.running && !model.capture(name:"").scenes.isEmpty)) }
    private func save() {
        guard canSave else { return }
        if let id = renaming, let i = model.prefs.setups.firstIndex(where:{ $0.id == id }) {
            model.prefs.setups[i].name = trimmed
        } else {
            let arrangement = model.capture(name:trimmed)
            model.prefs.setups.append(arrangement)
            model.lastSetup = arrangement.id
        }
        name = ""
        renaming = nil
    }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                Text(L("将当前屏幕上的应用、位置和分区尺寸保存为场景。打开场景时会隐藏其他应用，未保存的文件会保留。","Save the apps, positions and tile sizes on all displays. Opening a setup hides other apps without quitting them."))
                    .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                HStack {
                    TextField(L("场景名称","Setup name"),text:$name).textFieldStyle(.roundedBorder).focused($editingName).onSubmit(save)
                    Button {
                        editingName = true
                        DispatchQueue.main.async { NSApp.orderFrontCharacterPalette(nil) }
                    } label: { Image(systemName:"face.smiling") }
                    if renaming != nil { Button(L("取消","Cancel")) { renaming = nil; name = "" } }
                    Button(renaming != nil ? L("重命名","Rename") : L("保存当前布局","Save arrangement"), action:save)
                        .buttonStyle(.borderedProminent).disabled(!canSave)
                }
                .background {
                    if spotlight {
                        RoundedRectangle(cornerRadius: 10).fill(Color.accentColor.opacity(0.16)).padding(-7)
                    }
                }
                if model.prefs.setups.isEmpty {
                    ContentUnavailableView(L("还没有工作场景","No setups yet"), systemImage:"rectangle.3.group",
                                           description:Text(L("平铺窗口后，在上方输入名称并保存。","Tile your windows, then enter a name above.")))
                        .frame(maxWidth:.infinity,minHeight:210)
                }
                ForEach(model.prefs.setups) { saved in
                    let current = model.lastSetup == saved.id
                    let changed = current && !model.unchanged(saved)
                    VStack(alignment:.leading,spacing:12) {
                        HStack {
                            Text(saved.name).font(.headline).lineLimit(1).truncationMode(.middle).help(saved.name)
                            if current {
                                Text(changed ? L("布局已变更","Changed") : L("正在使用","Active"))
                                    .font(.caption.weight(.medium)).foregroundStyle(changed ? Color.orange : Color.green)
                                    .fixedSize()
                            }
                            Spacer()
                            if !model.hotkeys.setupLabel(saved.id).isEmpty {
                                Button(model.hotkeys.setupLabel(saved.id)) { editingShortcut = saved.id }
                                    .buttonStyle(.borderless).help(L("设置快捷键","Set shortcut"))
                            }
                            if changed {
                                Button(L("更新","Update")) { replacing = saved }
                                    .disabled(!model.running || model.capture(name:"").scenes.isEmpty)
                            }
                            Button(changed ? L("还原","Put back") : L("打开","Open")) {
                                editingShortcut = nil
                                model.openSetup(saved.id)
                            }.disabled(!model.running)
                            Menu {
                                Button(L("重命名","Rename")) {
                                    editingShortcut = nil
                                    name = saved.name
                                    renaming = saved.id
                                    editingName = true
                                }
                                Button(L("设置快捷键","Set shortcut")) { editingShortcut = saved.id }
                                Button(L("用当前布局更新","Update from screen")) { replacing = saved }
                                    .disabled(!model.running || model.capture(name:"").scenes.isEmpty)
                                Divider()
                                Button(L("删除场景","Delete setup"),role:.destructive) { deleting = saved }
                            } label:{ Image(systemName:"ellipsis.circle") }.menuStyle(.borderlessButton).fixedSize()
                        }
                        if editingShortcut == saved.id {
                            SetupShortcutEditor(hotkeys:model.hotkeys, id:saved.id) {
                                if editingShortcut == saved.id { editingShortcut = nil }
                            }
                        }
                        Divider()
                        ForEach(saved.scenes.indices,id:\.self) { index in
                            let scene = saved.scenes[index]
                            HStack(spacing:8) {
                                Image(systemName:"display")
                                Text(scene.name).fontWeight(.medium).lineLimit(1)
                                Text(scene.plan.layout?.name ?? "").foregroundStyle(.secondary)
                                Spacer()
                                SceneApplications(scene:scene, model:model)
                            }
                        }
                    }.padding(16).background(.background,in:RoundedRectangle(cornerRadius:14))
                }
            }.padding(24)
        }
        .confirmationDialog(L("删除这个场景？","Delete this setup?"),isPresented:Binding(get:{deleting != nil},set:{if !$0 { deleting = nil }}),presenting:deleting) { saved in
            Button(L("删除","Delete"),role:.destructive) {
                if renaming == saved.id { renaming = nil; name = "" }
                if editingShortcut == saved.id { editingShortcut = nil }
                if model.lastSetup == saved.id { model.lastSetup = nil }
                if model.pendingSetup?.saved.id == saved.id { model.pendingSetup = nil; model.veil.hide() }
                model.prefs.setups.removeAll { $0.id == saved.id }
            }
        }
        .confirmationDialog(L("替换场景中保存的布局？","Replace the saved arrangement?"),isPresented:Binding(get:{replacing != nil},set:{if !$0 { replacing = nil }}),presenting:replacing) { saved in
            Button(L("更新","Update")) {
                if model.running, let i = model.prefs.setups.firstIndex(where:{ $0.id == saved.id }) {
                    var arrangement = model.capture(name:saved.name)
                    guard !arrangement.scenes.isEmpty else { return }
                    arrangement.id = saved.id
                    model.prefs.setups[i] = arrangement
                    model.lastSetup = saved.id
                }
            }
        }
    }
}

private struct SceneApplications: View {
    let scene: Arrangement.Scene
    let model: Manager
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(scene.apps.indices, id: \.self) { i in
                    HStack(spacing: -4) {
                        ForEach(scene.apps[i].indices, id: \.self) { j in
                            let app = scene.apps[i][j]
                            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) {
                                Image(nsImage:NSWorkspace.shared.icon(forFile:url.path))
                                    .resizable().frame(width:26,height:26).help(model.appName(app))
                            } else {
                                Text(model.appName(app)).font(.caption).padding(.horizontal,4)
                            }
                        }
                    }.padding(4).background(.quaternary,in:RoundedRectangle(cornerRadius:8))
                }
            }
        }.defaultScrollAnchor(.trailing, for: .alignment)
            .frame(maxWidth:300).frame(height:34)
    }
}
