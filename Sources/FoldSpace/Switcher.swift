import AppKit
import SwiftUI
import Carbon.HIToolbox

// The switcher uses app icons and screen geometry, never window images.
private let switchTint = Color(red: 0.41, green: 0.40, blue: 0.965)

private final class OverviewPanel: NSPanel {
    private let acceptsKeys: Bool
    override var canBecomeKey: Bool { acceptsKeys }
    override var canBecomeMain: Bool { false }

    init<V: View>(screen: NSScreen, acceptsKeys: Bool, content: V) {
        self.acceptsKeys = acceptsKeys
        super.init(contentRect: screen.visibleFrame, styleMask: [.nonactivatingPanel, .borderless],
                   backing: .buffered, defer: false)
        animationBehavior = .none
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.transient, .ignoresCycle, .canJoinAllSpaces, .fullScreenAuxiliary]
        level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + (acceptsKeys ? 2 : 1))
        appearance = NSAppearance(named: .darkAqua)
        let blur = NSVisualEffectView(frame: .init(origin: .zero, size: screen.visibleFrame.size))
        blur.material = .hudWindow
        blur.blendingMode = .behindWindow
        blur.state = .active
        let host = NSHostingView(rootView: content.preferredColorScheme(.dark))
        host.sizingOptions = []
        host.frame = blur.bounds
        host.autoresizingMask = [.width, .height]
        blur.addSubview(host)
        contentView = blur
    }
}

private struct OverviewEntry: Identifiable {
    let id: WID
    let icon: NSImage
    let app: String
    let title: String

    init(_ window: LiveWindow) {
        id = window.id
        app = window.app
        let current = window.title.trimmingCharacters(in: .whitespacesAndNewlines)
        title = current == app ? "" : current
        icon = NSRunningApplication(processIdentifier: window.pid)?.icon
            ?? NSWorkspace.shared.icon(for: .application)
    }
}

private struct OverviewTile: Identifiable {
    var id: WID { entries[0].id }
    var frame: CGRect
    var entries: [OverviewEntry]
}

private final class OverviewSelection: ObservableObject {
    @Published var id: WID?
    var choose: (WID) -> Void = { _ in }
    var dismiss: () -> Void = {}
}

private struct OverviewCard: View {
    let entry: OverviewEntry
    let selected: Bool
    let compact: Bool
    let choose: (WID) -> Void
    @State private var hovered = false

    var body: some View {
        Button { choose(entry.id) } label: {
            let shape = RoundedRectangle(cornerRadius: compact ? 12 : 18, style: .continuous)
            let layout = compact ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(spacing: 12))
            layout {
                Image(nsImage: entry.icon).resizable().scaledToFit()
                    .frame(width: compact ? 32 : 62, height: compact ? 32 : 62)
                    .shadow(color: .black.opacity(0.20), radius: 5, y: 3)
                VStack(alignment: compact ? .leading : .center, spacing: 3) {
                    Text(entry.app).font(.system(size: compact ? 14 : 20, weight: .semibold))
                        .foregroundStyle(.white).lineLimit(1)
                    if !entry.title.isEmpty {
                        Text(entry.title).font(.system(size: compact ? 12 : 14))
                            .truncationMode(.middle).lineLimit(1)
                            .foregroundStyle(.white.opacity(selected ? 0.94 : 0.68))
                    }
                }
            }
            .padding(.horizontal, compact ? 12 : 18)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: compact ? .leading : .center)
            .background {
                shape.fill(LinearGradient(
                    colors: selected ? [switchTint.opacity(0.93), switchTint.opacity(0.48)]
                                     : [.white.opacity(hovered ? 0.20 : 0.12), .white.opacity(0.045)],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
                shape.strokeBorder(.white.opacity(selected ? 0.94 : (hovered ? 0.48 : 0.13)), lineWidth: selected ? 2 : 1)
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .id(entry.id)
    }
}

private struct OverviewStrip: View {
    let entries: [OverviewEntry]
    let vertical: Bool
    @ObservedObject var selection: OverviewSelection

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(vertical ? .vertical : .horizontal, showsIndicators: false) {
                let layout = vertical ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 6))
                layout {
                    ForEach(entries) { entry in
                        OverviewCard(entry: entry, selected: selection.id == entry.id, compact: true,
                                     choose: selection.choose)
                            .frame(width: vertical ? nil : 210, height: 55)
                    }
                }
            }
            .onChange(of: selection.id, initial: true) { _, id in
                if let id, entries.contains(where: { $0.id == id }) {
                    proxy.scrollTo(id, anchor: .center)
                }
            }
        }
    }
}

private struct OverviewView: View {
    let name: String
    let tiles: [OverviewTile]
    let minimized: [OverviewEntry]
    @ObservedObject var selection: OverviewSelection

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 8) {
                Label(name, systemImage: "display").font(.headline)
                Spacer()
                Label(L("切换窗口", "Switch windows"), systemImage: "rectangle.3.group")
                    .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            }
            ZStack(alignment: .topLeading) {
                Color.clear
                ForEach(tiles) { tile in
                    Group {
                        if tile.entries.count == 1 {
                            OverviewCard(entry: tile.entries[0], selected: selection.id == tile.id,
                                         compact: tile.frame.height < 148 || tile.frame.width < 175,
                                         choose: selection.choose)
                        } else {
                            VStack(alignment: .leading, spacing: 8) {
                                if tile.frame.height > 104 {
                                    Label("\(L("堆叠", "Stack"))  ·  \(tile.entries.count)", systemImage: "square.stack.3d.up.fill")
                                        .font(.caption.weight(.semibold)).foregroundStyle(.orange)
                                        .padding(.leading, 5)
                                }
                                OverviewStrip(entries: tile.entries, vertical: true, selection: selection)
                            }
                            .padding(8)
                            .background(.black.opacity(0.24), in: RoundedRectangle(cornerRadius: 18))
                        }
                    }
                    .frame(width: tile.frame.width, height: tile.frame.height)
                    .position(x: tile.frame.midX, y: tile.frame.midY)
                }
            }
            if !minimized.isEmpty {
                HStack(spacing: 14) {
                    Image(systemName: "minus.rectangle").font(.title2)
                        .help(L("最小化的窗口", "Minimized windows")).foregroundStyle(.secondary)
                    OverviewStrip(entries: minimized, vertical: false, selection: selection)
                }
                .frame(height: 56)
            }
            HStack(spacing: 24) {
                Text("← ↑ ↓ →   " + L("选择", "Select"))
                Text("↩   " + L("切换", "Switch"))
                Text("esc   " + L("取消", "Cancel"))
            }
            .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 38)
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.opacity(0.32).onTapGesture { selection.dismiss() })
    }
}

// Each screen has an independent, scaled map. Windows with the same bounds share one
// stack. If a floating window overlaps a tile, separate their cards along the axis
// with the most space. Very small overlapping fragments become a scrollable group.
private struct OverviewMap {
    let area: CGRect
    let board: CGSize
    var tiles: [OverviewTile] = []
    var minimized: [OverviewEntry] = []

    init(screen: NSScreen, originY: CGFloat, hasMinimized: Bool) {
        let frame = screen.visibleFrame
        area = CGRect(x: frame.minX, y: originY - frame.maxY, width: frame.width, height: frame.height)
        board = CGSize(width: max(160, frame.width - 76),
                       height: max(80, frame.height - (hasMinimized ? 190 : 120)))
    }

    mutating func append(_ window: LiveWindow) {
        let original = window.frame
        let width = min(board.width, max(148, board.width * original.width / area.width))
        let height = min(board.height, max(72, board.height * original.height / area.height))
        let x = (original.midX - area.minX) * board.width / area.width - width / 2
        let y = (original.midY - area.minY) * board.height / area.height - height / 2
        let rect = CGRect(x: max(0, min(board.width - width, x)), y: max(0, min(board.height - height, y)),
                          width: width, height: height)
        if let i = tiles.firstIndex(where: {
            abs($0.frame.midX - rect.midX) < 10 && abs($0.frame.midY - rect.midY) < 10
        }) {
            tiles[i].entries.append(OverviewEntry(window))
        } else {
            tiles.append(OverviewTile(frame: rect, entries: [OverviewEntry(window)]))
        }
    }

    mutating func arrange() {
        for i in tiles.indices {
            for j in 0..<i where !tiles[j].entries.isEmpty {
                let a = tiles[i].frame, b = tiles[j].frame
                let overlap = a.intersection(b)
                guard overlap.width > 4 && overlap.height > 4 else { continue }
                let horizontal = abs(a.midX - b.midX) > abs(a.midY - b.midY)
                let axis: CGRectEdge = horizontal ? .minXEdge : .minYEdge
                let before = horizontal ? a.midX < b.midX : a.midY < b.midY
                let first = before ? i : j, last = before ? j : i
                let cut = horizontal ? overlap.midX : overlap.midY
                let leading = horizontal ? tiles[first].frame.minX : tiles[first].frame.minY
                let trailing = horizontal ? tiles[last].frame.maxX : tiles[last].frame.maxY
                if min(cut - leading, trailing - cut) >= (horizontal ? 148 : 80) {
                    let start = horizontal ? tiles[last].frame.minX : tiles[last].frame.minY
                    tiles[first].frame = tiles[first].frame.divided(atDistance: cut - leading, from: axis).slice
                    tiles[last].frame = tiles[last].frame.divided(atDistance: cut - start, from: axis).remainder
                } else {
                    tiles[j].entries += tiles[i].entries
                    tiles[i].entries.removeAll()
                    break
                }
            }
        }
        tiles.removeAll { $0.entries.isEmpty }
        for i in tiles.indices { tiles[i].frame = tiles[i].frame.insetBy(dx: 4, dy: 4) }
    }

    func positions() -> [WID: CGPoint] {
        var points = [WID: CGPoint]()
        for tile in tiles {
            for (index, entry) in tile.entries.enumerated() {
                let y = tile.frame.minY + tile.frame.height * (CGFloat(index) + 0.5) / CGFloat(tile.entries.count)
                points[entry.id] = CGPoint(x: area.minX + 38 + tile.frame.midX, y: area.minY + 56 + y)
            }
        }
        for (index, entry) in minimized.enumerated() {
            points[entry.id] = CGPoint(x: area.minX + 74 + (CGFloat(index) + 0.5) * min(216, (board.width - 36) / CGFloat(minimized.count)),
                                       y: area.maxY - 76)
        }
        return points
    }
}

enum SwitcherNavigation {
    // Rebuild the cycle once, not on each Tab press. New focus notifications
    // must not shuffle it mid-gesture, and stale MRU entries must be ignored.
    static func order(visible: [WID], minimized: [WID], recent: [WID], active: WID?) -> [WID] {
        var remaining = Set(visible + minimized)
        let candidates = [active].compactMap { $0 } + recent + visible + minimized
        return candidates.filter { remaining.remove($0) != nil }
    }

    static func next(in order: [WID], from id: WID?, backward: Bool) -> WID? {
        guard let id, let index = order.firstIndex(of: id) else { return backward ? order.last : order.first }
        return order[(index + (backward ? -1 : 1) + order.count) % order.count]
    }

    static func neighbor(of id: WID, key: UInt16, order: [WID], centers: [WID: CGPoint]) -> WID {
        guard let from = centers[id], (123...126).contains(key) else { return id }
        let horizontal = key == kVK_LeftArrow || key == kVK_RightArrow
        let sign: CGFloat = key == kVK_LeftArrow || key == kVK_UpArrow ? -1 : 1
        var best = CGFloat.infinity
        var picked = id
        for candidate in order {
            guard let point = centers[candidate] else { continue }
            let dx = point.x - from.x, dy = point.y - from.y
            let forward = (horizontal ? dx : dy) * sign
            let cross = abs(horizontal ? dy : dx)
            // Small centre offsets in adjacent rows must not turn a horizontal
            // arrow into a vertical hop within a stack, or vice versa.
            guard forward > 1, cross <= 2 * forward else { continue }
            let distance = hypot(forward, cross) + cross * min(4, cross / forward)
            if distance < best { best = distance; picked = candidate }
        }
        return picked
    }
}

final class Switcher {
    private let selection = OverviewSelection()
    private var panels: [OverviewPanel] = []
    private var order: [WID] = []
    private var items: [WID: LiveWindow] = [:]
    private var centers: [WID: CGPoint] = [:]
    private var onPick: ((LiveWindow) -> Void)?
    private var held: NSEvent.ModifierFlags = []
    private var inputMonitor: Any?
    private var outsideClick: Any?
    private var screenObserver: NSObjectProtocol?
    private var releaseTimer: Timer?
    var isVisible: Bool { onPick != nil }

    func cycle(windows: [LiveWindow], minimized: [LiveWindow], recent: [WID], active: WID?,
               modifiers: NSEvent.ModifierFlags, backward: Bool, select: @escaping (LiveWindow) -> Void) {
        if isVisible {
            advance(backward)
            return
        }
        var live: [LiveWindow] = [], mini: [LiveWindow] = []
        for window in windows where items[window.id] == nil {
            items[window.id] = window
            live.append(window)
        }
        for window in minimized where items[window.id] == nil {
            items[window.id] = window
            mini.append(window)
        }
        order = SwitcherNavigation.order(visible: live.map(\.id), minimized: mini.map(\.id), recent: recent, active: active)
        guard !order.isEmpty else { return }
        selection.id = active
        held = modifiers.intersection([.option, .control, .command])
        onPick = select
        advance(backward)
        // A short tap switches to the previous window without paying for icons or titles.
        if released { finish(); return }
        let screens = NSScreen.screens
        guard let first = screens.first else { cancel(); return }
        let originY = first.frame.maxY
        let areas = screens.map {
            CGRect(x: $0.frame.minX, y: originY - $0.frame.maxY, width: $0.frame.width, height: $0.frame.height)
        }
        func display(_ window: LiveWindow) -> Int {
            func overlap(_ rect: CGRect) -> CGFloat {
                let piece = window.frame.intersection(rect)
                return piece.isNull ? 0 : piece.width * piece.height
            }
            return areas.indices.max { overlap(areas[$0]) < overlap(areas[$1]) } ?? 0
        }
        selection.choose = { [weak self] id in self?.finish(id) }
        selection.dismiss = { [weak self] in self?.cancel() }
        let visibleByScreen = Dictionary(grouping: live, by: display)
        let miniByScreen = Dictionary(grouping: mini, by: display)
        for (i, screen) in screens.enumerated() {
            guard visibleByScreen[i] != nil || miniByScreen[i] != nil else { continue }
            var map = OverviewMap(screen: screen, originY: originY, hasMinimized: miniByScreen[i] != nil)
            for window in visibleByScreen[i] ?? [] {
                if released { finish(); return }
                map.append(window)
            }
            for window in miniByScreen[i] ?? [] {
                if released { finish(); return }
                map.minimized.append(OverviewEntry(window))
            }
            map.arrange()
            centers.merge(map.positions()) { a, _ in a }
            let view = OverviewView(name: screen.localizedName, tiles: map.tiles, minimized: map.minimized, selection: selection)
            panels.append(OverviewPanel(screen: screen, acceptsKeys: true, content: view))
        }
        if released { finish(); return }
        panels.forEach { $0.orderFrontRegardless() }
        panels.first?.makeKey()
        // A nonactivating key panel takes arrows and Return locally. Only inspect the
        // held modifiers to catch a release that goes to another process or Space.
        inputMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            guard let self, self.isVisible else { return event }
            if event.type == .flagsChanged {
                if !event.modifierFlags.isSuperset(of: self.held) { self.finish() }
                return event
            }
            switch Int(event.keyCode) {
            case kVK_Escape: self.cancel()
            case kVK_Return, kVK_ANSI_KeypadEnter: self.finish()
            case kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow: self.move(keyCode: event.keyCode)
            default: return event
            }
            return nil
        }
        // A click on the Dock, a menu or another display dismisses the
        // switcher. Releasing Option afterwards must not steal focus back.
        outsideClick = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.cancel()
        }
        let timer = Timer(timeInterval: 1 / 40, repeats: true) { [weak self] _ in
            guard let self else { return }
            if IsSecureEventInputEnabled() { self.cancel() }
            else if self.released { self.finish() }
        }
        releaseTimer = timer
        RunLoop.main.add(timer, forMode: .common)
        screenObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                                  object: nil, queue: .main) { [weak self] _ in self?.cancel() }
    }

    private var released: Bool { held.isEmpty || !NSEvent.modifierFlags.isSuperset(of: held) }

    private func advance(_ backward: Bool) {
        selection.id = SwitcherNavigation.next(in: order, from: selection.id, backward: backward)
    }

    func move(keyCode: UInt16) {
        guard let id = selection.id else { return }
        selection.id = SwitcherNavigation.neighbor(of: id, key: keyCode, order: order, centers: centers)
    }

    private func finish(_ id: WID? = nil) {
        let pick = onPick
        let window = (id ?? selection.id).flatMap { items[$0] }
        cancel()
        if let window { pick?(window) }
    }

    func cancel() {
        onPick = nil
        releaseTimer?.invalidate()
        releaseTimer = nil
        if let inputMonitor { NSEvent.removeMonitor(inputMonitor); self.inputMonitor = nil }
        if let outsideClick { NSEvent.removeMonitor(outsideClick); self.outsideClick = nil }
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver); self.screenObserver = nil }
        for panel in panels { panel.orderOut(nil); panel.contentView = nil }
        panels.removeAll()
        centers.removeAll()
        items.removeAll()
        order.removeAll()
        selection.id = nil
    }

    deinit { cancel() }
}

private final class VeilClock: ObservableObject {
    @Published var remaining = 20
}

private struct VeilView: View {
    let name: String
    @ObservedObject var clock: VeilClock
    let dismiss: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.26).onTapGesture(perform: dismiss)
            VStack(spacing: 15) {
                ZStack {
                    Circle().stroke(.white.opacity(0.12), lineWidth: 4)
                    Circle().trim(from: 0, to: CGFloat(clock.remaining) / 20)
                        .stroke(switchTint, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 0.3), value: clock.remaining)
                    Text("\(clock.remaining)").font(.system(size: 20, weight: .medium, design: .rounded))
                        .monospacedDigit()
                }
                .frame(width: 58, height: 58)
                Text(name).font(.title2.bold()).lineLimit(1).truncationMode(.middle)
                Text(L("正在打开应用并排列窗口…", "Opening apps and arranging windows…"))
                    .foregroundStyle(.secondary)
                Button(action: dismiss) {
                    HStack(spacing: 8) {
                        Text(L("显示桌面", "Show my screen"))
                        Text("esc").foregroundStyle(.secondary).font(.caption)
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 4))
                    }
                    .padding(.vertical, 6).padding(.horizontal, 11)
                    .background(.white.opacity(0.09), in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(30).frame(width: 360)
            .background(Color(white: 0.11).opacity(0.85), in: RoundedRectangle(cornerRadius: 24))
            .overlay(RoundedRectangle(cornerRadius: 24).stroke(.white.opacity(0.12)))
            .shadow(color: .black.opacity(0.3), radius: 26, y: 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private let veilSignature: OSType = 0x4653564C  // FSVL, distinct from the main shortcut service

final class LaunchVeil {
    private let clock = VeilClock()
    private var panels: [OverviewPanel] = []
    private var timer: Timer?
    private var handler: EventHandlerRef?
    private var escape: EventHotKeyRef?

    func show(name: String) {
        hide()
        guard !needsInput() else { return }
        clock.remaining = 20
        let deadline = ProcessInfo.processInfo.systemUptime + 20
        for screen in NSScreen.screens {
            let view = VeilView(name: name, clock: clock) { [weak self] in self?.hide() }
            let panel = OverviewPanel(screen: screen, acceptsKeys: false, content: view)
            panels.append(panel)
            panel.orderFrontRegardless()
        }
        // Register Escape only while visible. Don't make a panel key or monitor
        // other apps' keystrokes while the user is waiting for apps to open.
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            let result = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &key)
            guard result == noErr, key.signature == veilSignature else { return OSStatus(eventNotHandledErr) }
            let service = Unmanaged<LaunchVeil>.fromOpaque(context).takeUnretainedValue()
            service.hide()
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
        if status == noErr {
            RegisterEventHotKey(UInt32(kVK_Escape), 0, EventHotKeyID(signature: veilSignature, id: 1),
                                GetApplicationEventTarget(), 0, &escape)
        }
        let tick = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            guard let self else { return }
            let remaining = Int(ceil(deadline - ProcessInfo.processInfo.systemUptime))
            if remaining <= 0 || self.needsInput() || self.panels.count != NSScreen.screens.count {
                self.hide()
            } else if remaining != self.clock.remaining {
                self.clock.remaining = remaining
            }
        }
        timer = tick
        RunLoop.main.add(tick, forMode: .common)
    }

    private func needsInput() -> Bool {
        if IsSecureEventInputEnabled() { return true }
        guard let front = NSWorkspace.shared.frontmostApplication else { return false }
        if ["com.apple.SecurityAgent", "com.apple.CoreServicesUIAgent", "com.apple.UserNotificationCenter"]
            .contains(front.bundleIdentifier ?? "") { return true }
        guard AXIsProcessTrusted() else { return false }
        let app = AXUIElementCreateApplication(front.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.04)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return false }
        let window = focused as! AXUIElement
        AXUIElementSetMessagingTimeout(window, 0.04)
        let keys = [kAXRoleAttribute, kAXSubroleAttribute, kAXModalAttribute, "AXSheets"] as CFArray
        var values: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(window, keys, [], &values) == .success,
              let info = values as? [Any], info.count == 4 else { return false }
        return (info[0] as? String) == kAXSheetRole || (info[1] as? String) == kAXDialogSubrole
            || (info[2] as? Bool) == true || (info[3] as? [Any])?.isEmpty == false
    }

    func hide() {
        if let escape { UnregisterEventHotKey(escape); self.escape = nil }
        if let handler { RemoveEventHandler(handler); self.handler = nil }
        timer?.invalidate()
        timer = nil
        for panel in panels { panel.orderOut(nil); panel.contentView = nil }
        panels.removeAll()
    }

    deinit { hide() }
}
