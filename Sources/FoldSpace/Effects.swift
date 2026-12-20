import AppKit

struct EffectTile {
    let frame: CGRect
    let windows: [LiveWindow] // Frontmost first.
    let floating: Bool
}

/// Keep the displayed marks anchored when the model rotates the active window
/// to the front. A click on a second mark must not swap the marks themselves.
enum EffectLayout {
    static func anchored(_ ids: [WID], previous: [WID]) -> [WID] {
        guard let first = previous.first(where: ids.contains),
              let i = ids.firstIndex(of: first), i != 0 else { return ids }
        return Array(ids[i...] + ids[..<i])
    }

    static func chipRange(count: Int, selected: Int, capacity: Int) -> Range<Int> {
        let visible = max(0, min(count, capacity))
        let first = max(0, min(selected - visible / 2, count - visible))
        return first..<(first + visible)
    }

    static func screen(for frame: CGRect, in screens: [String: CGRect]) -> String? {
        // The caller may deliberately omit a display occupied by a fullscreen
        // app. Never relocate that display's grip to another available screen.
        var area: CGFloat = 0
        var key: String?
        for (name, rect) in screens {
            let intersection = rect.intersection(frame)
            guard !intersection.isEmpty else { continue }
            let score = intersection.width * intersection.height
            if score > area { key = name; area = score }
        }
        return key
    }
}

/// All inputs and drop coordinates are in AX space. Only panel layout uses AppKit space.
private func flippedFrame(_ rect: CGRect) -> CGRect {
    CGRect(x: rect.minX, y: (NSScreen.screens.first?.frame.maxY ?? 0) - rect.maxY,
           width: rect.width, height: rect.height)
}

private func pointerAX() -> CGPoint {
    flippedFrame(CGRect(origin: NSEvent.mouseLocation, size: .zero)).origin
}

private final class Overlay: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(_ view: NSView, interactive: Bool = false, level: NSWindow.Level = .normal) {
        super.init(contentRect: view.bounds, styleMask: [.nonactivatingPanel, .borderless],
                   backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        animationBehavior = .none
        collectionBehavior = [.transient, .ignoresCycle, .moveToActiveSpace, .fullScreenAuxiliary]
        ignoresMouseEvents = !interactive
        self.level = level
        contentView = view
    }

    func position(_ rect: CGRect) {
        if frame != rect { setFrame(rect, display: true) }
    }
}

/// A backdrop is a normal-level window. Ordering it immediately below the selected
/// CG window leaves native sheets, shadows, popovers and title bars intact.
private final class Backdrop: NSView {
    private let material = NSVisualEffectView()
    private let tint = NSView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        material.appearance = NSAppearance(named: .darkAqua)
        material.blendingMode = .behindWindow
        material.material = .hudWindow
        material.state = .active
        tint.wantsLayer = true
        for child in [material, tint] {
            child.frame = bounds
            child.autoresizingMask = [.width, .height]
            addSubview(child)
        }
    }
    required init?(coder: NSCoder) { nil }

    func update(color: NSColor, blur: Bool) {
        material.isHidden = !blur
        tint.layer?.backgroundColor = color.cgColor
    }

    // The opaque base covers the desktop from the first frame. Only the two
    // shaded leaves above it slide, avoiding a brief reveal of hidden windows.
    func slideIn() {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              let layer = tint.layer, !bounds.isEmpty else { return }
        for side: CGFloat in [-1, 1] {
            let leaf = CAGradientLayer()
            leaf.colors = [NSColor.clear.cgColor, NSColor.black.withAlphaComponent(0.20).cgColor]
            leaf.startPoint = CGPoint(x: side < 0 ? 0 : 1, y: 0.5)
            leaf.endPoint = CGPoint(x: side < 0 ? 1 : 0, y: 0.5)
            leaf.frame = CGRect(x: side < 0 ? 0 : bounds.midX, y: 0, width: bounds.midX, height: bounds.height)
            layer.addSublayer(leaf)
            let move = CABasicAnimation(keyPath: "transform.translation.x")
            move.fromValue = side * bounds.midX
            move.toValue = 0
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1
            fade.toValue = 0
            let group = CAAnimationGroup()
            group.duration = 0.33
            group.timingFunction = CAMediaTimingFunction(name: .easeOut)
            move.duration = group.duration
            fade.duration = group.duration
            group.animations = [move,fade]
            leaf.opacity = 0
            leaf.add(group, forKey: "slide")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.38) { [weak leaf] in leaf?.removeFromSuperlayer() }
        }
    }
}

private final class ReservedEdges: NSView {
    var inner = CGRect.zero
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(rect: bounds)
        path.appendRect(inner)
        path.windingRule = .evenOdd
        NSColor.systemBlue.withAlphaComponent(0.42).setFill()
        path.fill()
        let line = NSBezierPath(rect: inner.insetBy(dx: 1, dy: 1))
        line.lineWidth = 2
        NSColor.systemBlue.setStroke()
        line.stroke()
    }
}

private final class Outline: NSView {
    var color: NSColor = .controlAccentColor
    var thickness: CGFloat = 3
    var glow = false
    var target = false

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 8 - thickness / 2, dy: 8 - thickness / 2)
        if glow {
            let band = CGRect(x: rect.minX + 12, y: rect.maxY - 1, width: max(1, rect.width - 24), height: 2)
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowColor = color
            shadow.shadowBlurRadius = 6
            shadow.shadowOffset = .zero
            shadow.set()
            let end = color.withAlphaComponent(0)
            NSGradient(colors: [end, color, color, end])?.draw(in: band, angle: 0)
            NSGraphicsContext.restoreGraphicsState()
            return
        }
        let path = NSBezierPath(roundedRect: rect, xRadius: 12, yRadius: 12)
        if target {
            color.withAlphaComponent(0.18).setFill()
            path.fill()
        }
        color.setStroke()
        path.lineWidth = thickness
        path.stroke()
    }
}

private final class Grip: NSView {
    var ids: [WID] = []
    var shown: WID?
    var current = false
    var select: ((WID) -> Void)?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func segments() -> [CGRect] {
        guard !ids.isEmpty else { return [] }
        let unit = bounds.width / CGFloat(ids.count + (current ? 1 : 0))
        var x: CGFloat = 0
        return ids.indices.map { i in
            let w = ids[i] == shown && current ? 2 * unit : unit
            defer { x += w }
            let width = current ? max(1, w - 3) : min(w, 5)
            return CGRect(x: x + (w - width) / 2, y: current ? 2 : 1.5, width: width, height: current ? 4 : 5)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        for (i, segment) in segments().enumerated() {
            let base: NSColor = ids.count == 1 ? .systemGray : .systemOrange
            base.withAlphaComponent(ids[i] == shown ? 1 : 0.58).setFill()
            NSBezierPath(roundedRect: segment, xRadius: 2.5, yRadius: 2.5).fill()
        }
    }

    override func mouseDown(with event: NSEvent) {
        let x = convert(event.locationInWindow, from: nil).x
        let marks = segments()
        if let i = marks.indices.min(by: { abs(marks[$0].midX - x) < abs(marks[$1].midX - x) }) {
            select?(ids[i])
        }
    }
}

private func pill(_ title: String, maxWidth: CGFloat, themed: Bool = false) -> NSVisualEffectView {
    let label = NSTextField(labelWithString: title)
    label.font = .systemFont(ofSize: 13, weight: .medium)
    label.textColor = themed ? .labelColor : .white
    label.alignment = .center
    label.lineBreakMode = .byTruncatingMiddle
    let width = min(maxWidth, label.intrinsicContentSize.width + 38)
    let view = hud(CGSize(width: width, height: 38), radius: 19)
    if themed {
        view.appearance = NSApp?.appearance
        view.material = .popover
    }
    label.frame = view.bounds.insetBy(dx: 12, dy: 10)
    view.addSubview(label)
    return view
}

private func hud(_ size: CGSize, radius: CGFloat) -> NSVisualEffectView {
    let view = NSVisualEffectView(frame: CGRect(origin: .zero, size: size))
    view.appearance = NSAppearance(named: .darkAqua)
    view.blendingMode = .behindWindow
    view.material = .hudWindow
    view.state = .active
    view.wantsLayer = true
    view.layer?.cornerRadius = radius
    view.layer?.cornerCurve = .continuous
    view.layer?.masksToBounds = true
    view.layer?.borderWidth = 0.75
    view.layer?.borderColor = NSColor.white.withAlphaComponent(0.22).cgColor
    return view
}

/// Click targets are separate from passive effects. Only chips track drags or
/// consume scroll / middle-click events.
private final class BarButton: NSButton {
    var invoke: (() -> Void)?
    var remove: (() -> Void)?
    var drag: ((Bool) -> Void)?
    var scroll: ((CGFloat) -> Void)?
    private var tracking: NSTrackingArea?
    private var start: CGPoint?
    private var dragging = false
    private var normal: NSColor = .clear
    private let xmark = NSImageView()

    init(_ rect: CGRect, label: String, icon: NSImage?, caption: String? = nil, chip: Bool = false, selected: Bool = false) {
        super.init(frame: rect)
        isBordered = false
        title = ""
        focusRingType = .none
        setAccessibilityLabel(label)
        wantsLayer = true
        layer?.cornerRadius = 8
        normal = selected ? .systemOrange.withAlphaComponent(0.25) : .clear
        layer?.backgroundColor = normal.cgColor
        let iconWidth: CGFloat = chip ? 19 : 16
        let iconView = NSImageView(frame: CGRect(x: label.isEmpty ? (rect.width-iconWidth)/2 : 8, y: (rect.height-iconWidth)/2, width: iconWidth, height: iconWidth))
        iconView.image = icon
        iconView.contentTintColor = chip ? nil : .white
        addSubview(iconView)
        if !label.isEmpty {
            let name = NSTextField(labelWithString: label)
            name.lineBreakMode = .byTruncatingTail
            name.font = .systemFont(ofSize: 12, weight: .medium)
            name.textColor = .white
            name.frame = CGRect(x: 31, y: caption == nil ? (rect.height-16)/2 : 20,
                                width: rect.width - (chip ? 52 : 35), height: 16)
            addSubview(name)
        }
        if let caption {
            let hint = NSTextField(labelWithString: caption)
            hint.font = .systemFont(ofSize: 10.5, weight: .medium)
            hint.textColor = .white.withAlphaComponent(0.64)
            hint.frame = CGRect(x: 31, y: 5, width: rect.width-35, height: 14)
            addSubview(hint)
        }
        if chip {
            xmark.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: L("关闭", "Close"))
            xmark.contentTintColor = .white.withAlphaComponent(0.88)
            xmark.frame = CGRect(x: rect.width - 19, y: (rect.height-14)/2, width: 14, height: 14)
            xmark.isHidden = true
            addSubview(xmark)
        }
    }

    required init?(coder: NSCoder) { nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }
    override func accessibilityPerformPress() -> Bool { invoke?(); return true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }
    override func mouseEntered(with event: NSEvent) {
        layer?.backgroundColor = NSColor.white.withAlphaComponent(0.14).cgColor
        xmark.isHidden = false
    }
    override func mouseExited(with event: NSEvent) {
        layer?.backgroundColor = normal.cgColor
        xmark.isHidden = true
    }
    override func mouseDown(with event: NSEvent) {
        start = event.locationInWindow
        dragging = false
    }
    override func mouseDragged(with event: NSEvent) {
        guard let start, let drag else { return }
        let p = event.locationInWindow
        if !dragging && hypot(p.x - start.x, p.y - start.y) < 5 { return }
        dragging = true
        drag(false)
    }
    override func mouseUp(with event: NSEvent) {
        defer { start = nil; dragging = false }
        guard start != nil else { return }
        if dragging { drag?(true); return }
        let p = convert(event.locationInWindow, from: nil)
        guard bounds.contains(p) else { return }
        if let remove, p.x >= bounds.maxX - 22 { remove() }
        else { invoke?() }
    }
    override func otherMouseDown(with event: NSEvent) {
        if event.buttonNumber == 2 { remove?() }
    }
    override func scrollWheel(with event: NSEvent) {
        guard event.momentumPhase.isEmpty else { return }
        scroll?(abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) ? event.scrollingDeltaX : event.scrollingDeltaY)
    }
}

final class Effects {
    var action: ((Action) -> Void)?
    var select: ((WID) -> Void)?
    var close: ((WID) -> Void)?
    var drop: ((WID, CGPoint) -> Void)?
    var sendTo: ((String) -> Void)?
    var keyLabel: ((Action) -> String)?
    var room: [String: Int] = [:]
    var stackOnMove = false

    private var panels = [String: Overlay]()
    private var screens = [String: CGRect]()
    private var names = [String: String]()
    private var tiles = [EffectTile]()
    private var activeTile: EffectTile?
    private var activeDisplay: String?
    private var markOrders = [WID: [WID]]()
    private var focused = false
    private var bar: Overlay?
    private var gripRect = CGRect.zero
    private var entered: TimeInterval?
    private var exited: TimeInterval?
    private var monitor: Timer?
    private var dragging = false
    private var menuOpen = false
    private var option = false
    private var lastScroll = 0.0
    private var toast: Overlay?
    private var toastExpiry: Timer?
    private var target: Overlay?
    private var targetText = ""
    private var edgePreview: Overlay?
    private var edgeExpiry: Timer?

    var isInteracting: Bool { bar != nil || dragging || menuOpen || entered != nil }

    deinit {
        monitor?.invalidate()
        toastExpiry?.invalidate()
        edgeExpiry?.invalidate()
    }

    func hide() {
        stopTracking()
        for panel in panels.values { panel.orderOut(nil) }
        panels.removeAll()
        toastExpiry?.invalidate()
        toast?.orderOut(nil)
        toast = nil
        highlight(nil, text: "")
        tiles = []
        activeTile = nil
        activeDisplay = nil
        markOrders.removeAll()
    }

    private func screenKey(for frame: CGRect) -> String? {
        EffectLayout.screen(for: frame, in: screens)
    }

    func render(tiles: [EffectTile], active: LiveWindow?, screens: [String: CGRect], names: [String: String],
                style: Int, thickness: CGFloat, color: NSColor, quick: Bool, dim: CGFloat, blur: Bool,
                clean: [String: [WID]], background: Int, focus: Bool) {
        let oldScreens = self.screens
        self.screens = screens
        self.names = names
        self.tiles = tiles
        activeDisplay = active.flatMap { screenKey(for: $0.frame) }
        // Our own settings window is intentionally absent from the AX scan. An
        // empty presentation screen must not cover the controls for leaving it.
        let ownWindow = NSApp?.isActive == true ? NSApp.mainWindow ?? NSApp.keyWindow : nil
        var used = Set<String>()
        var nextOrders = [WID: [WID]]()
        var current: EffectTile?
        func panel(_ id: String, _ view: @autoclosure () -> NSView, _ frame: CGRect) -> Overlay {
            used.insert(id)
            let result = panels[id] ?? Overlay(view())
            panels[id] = result
            result.position(frame)
            return result
        }
        // Clean Space receives IDs in the same front-to-back order as the AX scan.
        for (key, area) in screens {
            let rect = flippedFrame(area)
            let controls = ownWindow.flatMap { $0.isVisible && $0.level == .normal && $0.frame.intersects(rect) ? $0 : nil }
            if let ids = clean[key] {
                let entering = panels["clean." + key] == nil
                let p = panel("clean." + key, Backdrop(frame: rect), rect)
                let colors = [NSColor(srgbRed: 0.11, green: 0.12, blue: 0.14, alpha: 1),
                              NSColor(srgbRed: 0.89, green: 0.92, blue: 0.95, alpha: 1),
                              NSColor(srgbRed: 0.70, green: 0.67, blue: 0.62, alpha: 1)]
                (p.contentView as? Backdrop)?.update(color: colors[min(2, max(0, background))], blur: false)
                if let last = ids.last { p.order(.below, relativeTo: Int(last)) }
                else if let controls { p.order(.below, relativeTo: controls.windowNumber) }
                else { p.orderFrontRegardless() }
                if entering { (p.contentView as? Backdrop)?.slideIn() }
            }
            if dim > 0 {
                let p = panel("dim." + key, Backdrop(frame: rect), rect)
                (p.contentView as? Backdrop)?.update(color: .black.withAlphaComponent(dim), blur: blur)
                if let controls { p.order(.below, relativeTo: controls.windowNumber) }
                else if let active, active.frame.intersects(area) { p.order(.below, relativeTo: Int(active.id)) }
                else { p.orderFrontRegardless() }
            }
        }

        for tile in tiles {
            guard let front = tile.windows.first, let key = screenKey(for: tile.frame), let screen = screens[key] else { continue }
            let isActive = active?.id == front.id
            if let visible = clean[key], !visible.contains(front.id) { continue }
            if !isActive, focus, let active, active.frame.intersects(tile.frame) { continue }
            if isActive && quick { current = tile }
            let rect = flippedFrame(tile.frame)
            var gripAnchor = Int(front.id)
            if (style == 2 && !tile.floating) || (isActive && (style == 1 || style == 3)) {
                let p = panel("edge.\(front.id)", Outline(), rect.insetBy(dx: -8, dy: -8))
                if let outline = p.contentView as? Outline {
                    outline.color = isActive ? color : color.withAlphaComponent(0.52)
                    outline.thickness = thickness
                    outline.glow = style == 3
                    outline.needsDisplay = true
                }
                p.order(.above, relativeTo: Int(front.id))
                gripAnchor = p.windowNumber
            }
            let visible = tile.windows.map(\.id)
            guard quick && (isActive || visible.count > 1) else { continue }
            let previous = visible.lazy.compactMap { self.markOrders[$0] }.first ?? []
            let ids = EffectLayout.anchored(visible, previous: previous)
            for id in ids { nextOrders[id] = ids }
            let bounds = flippedFrame(screen)
            let width = min(bounds.width, rect.width, ids.count == 1 ? 46 : CGFloat(isActive ? 18 * (ids.count+1) : 11 * ids.count))
            let x = min(max(bounds.minX, (rect.midX - width / 2).rounded()), bounds.maxX - width)
            let frame = CGRect(x: x, y: min(rect.maxY, bounds.maxY - 8),
                               width: width, height: 8)
            let p = panel("grip.\(front.id)", Grip(), frame)
            p.ignoresMouseEvents = ids.count == 1
            if let grip = p.contentView as? Grip {
                grip.ids = ids
                grip.shown = front.id
                grip.current = isActive
                grip.select = select
                grip.needsDisplay = true
            }
            p.order(.above, relativeTo: gripAnchor)
            if isActive { gripRect = frame.insetBy(dx: -3, dy: -2) }
        }
        for key in Set(panels.keys).subtracting(used) {
            panels.removeValue(forKey: key)?.orderOut(nil)
        }
        markOrders = nextOrders
        if let firstStack = tiles.first(where: { $0.windows.count > 1 && !$0.floating }),
           !UserDefaults.standard.bool(forKey: "didShowFirstStack") {
            UserDefaults.standard.set(true,forKey:"didShowFirstStack")
            let hint = keyLabel?(.stackNext) ?? ""
            notice(L("窗口已堆叠", "Windows stacked") + (hint.isEmpty ? "" : "  ·  " + hint),
                   on: screenKey(for: firstStack.frame))
        }
        let members = current?.windows.map(\.id) ?? []
        let previous = activeTile?.windows.map(\.id) ?? []
        let sameTile = current?.frame == activeTile?.frame && current?.floating == activeTile?.floating
            && focus == focused && screens == oldScreens && !Set(previous).isDisjoint(with: members)
        if !sameTile && !dragging { closeBar() }
        focused = focus
        activeTile = current
        if sameTile && members != previous && bar != nil && !dragging { rebuildBar() }
        if current != nil && monitor == nil {
            let timer = Timer(timeInterval: 0.08, repeats: true) { [weak self] _ in self?.trackPointer() }
            timer.tolerance = 0.025
            RunLoop.main.add(timer, forMode: .common)
            monitor = timer
        } else if current == nil && !dragging {
            stopTracking()
        }
    }

    func previewEdges(area: CGRect, inner: CGRect) {
        let panelFrame = flippedFrame(area)
        let content = flippedFrame(inner).intersection(panelFrame)
        guard !panelFrame.isEmpty, !content.isEmpty else { return }
        let view = edgePreview?.contentView as? ReservedEdges ?? ReservedEdges(frame: CGRect(origin: .zero, size: panelFrame.size))
        let panel = edgePreview ?? Overlay(view, level: .floating)
        panel.position(panelFrame)
        view.inner = content.offsetBy(dx: -panelFrame.minX, dy: -panelFrame.minY)
        view.needsDisplay = true
        panel.orderFrontRegardless()
        edgePreview = panel
        edgeExpiry?.invalidate()
        edgeExpiry = Timer.scheduledTimer(withTimeInterval: 1, repeats: false) { [weak self] _ in
            self?.edgePreview?.orderOut(nil)
            self?.edgePreview = nil
        }
    }

    func highlight(_ frame: CGRect?, text: String) {
        edgeExpiry?.invalidate()
        edgePreview?.orderOut(nil)
        edgePreview = nil
        let rect = frame.map { flippedFrame($0).insetBy(dx: -8, dy: -8) }
        if let rect, target?.frame == rect, text == targetText { return }
        target?.orderOut(nil)
        target = nil
        guard let rect else { return }
        let view = Outline(frame: CGRect(origin: .zero, size: rect.size))
        view.target = true
        let label = pill(text, maxWidth: rect.width)
        label.setFrameOrigin(CGPoint(x: (rect.width-label.frame.width)/2, y: (rect.height-label.frame.height)/2))
        view.addSubview(label)
        let p = Overlay(view, level: .floating)
        p.position(rect)
        p.orderFrontRegardless()
        targetText = text
        target = p
    }

    func notice(_ message: String) {
        notice(message, on: activeDisplay)
    }

    private func notice(_ message: String, on key: String?) {
        toastExpiry?.invalidate()
        toast?.orderOut(nil)
        guard let area = key.flatMap({ screens[$0] }).map(flippedFrame)
                ?? NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })?.visibleFrame
                ?? NSScreen.main?.visibleFrame else { return }
        let view = pill(message, maxWidth: area.width * 0.88, themed: true)
        let p = Overlay(view, level: .popUpMenu)
        p.hasShadow = true
        p.setFrameOrigin(CGPoint(x: (area.midX - view.bounds.width / 2).rounded(), y: area.minY + 32))
        p.orderFrontRegardless()
        toast = p
        toastExpiry = Timer.scheduledTimer(withTimeInterval: 2.1, repeats: false) { [weak self] _ in
            self?.toast?.orderOut(nil)
            self?.toast = nil
        }
    }

    private func stopTracking() {
        monitor?.invalidate()
        monitor = nil
        if dragging { highlight(nil, text: "") }
        dragging = false
        closeBar()
    }

    private func closeBar() {
        bar?.orderOut(nil)
        bar = nil
        entered = nil
        exited = nil
    }

    private func trackPointer() {
        guard !dragging, !menuOpen, NSEvent.pressedMouseButtons == 0 else { return }
        let p = NSEvent.mouseLocation
        if NSApp?.isActive == true, let window = NSApp.mainWindow, window.isVisible, window.frame.contains(p) {
            if isInteracting { closeBar() }
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        let held = NSEvent.modifierFlags.contains(.option)
        if let bar {
            if bar.frame.insetBy(dx: -4, dy: -5).contains(p) || gripRect.contains(p) {
                exited = nil
                if option != held { rebuildBar() }
            } else if now - (exited ?? now) > 0.22 {
                closeBar()
            } else if exited == nil { exited = now }
        } else if gripRect.contains(p) {
            if now - (entered ?? now) >= 0.25 { rebuildBar() }
            else if entered == nil { entered = now }
        } else { entered = nil }
    }

    private func rebuildBar() {
        guard let tile = activeTile, let key = screenKey(for: tile.frame), let area = screens[key] else { closeBar(); return }
        let bounds = flippedFrame(area)
        option = NSEvent.modifierFlags.contains(.option)
        let others = orderedDisplays.filter { $0 != key }
        let stacked = tile.windows.count > 1
        let count = (tile.floating ? 1 : 3) + (others.isEmpty ? 0 : 1)
        let width = min(bounds.width - 12, max(stacked ? 392 : 0, CGFloat(count) * 121 + 16))
        let size = CGSize(width: width, height: stacked ? 96 : 56)
        let view = hud(size, radius: 15)
        let cell = (width - 16) / CGFloat(count)
        var cursor: CGFloat = 8
        func command(_ label: String, _ icon: String, _ action: Action?) -> BarButton {
            let key = action.flatMap { keyLabel?($0) } ?? ""
            let button = BarButton(CGRect(x: cursor, y: size.height-49, width: cell, height: 42), label: label,
                                   icon: NSImage(systemSymbolName: icon, accessibilityDescription: nil),
                                   caption: key.isEmpty ? nil : key)
            if let action {
                button.invoke = { [weak self] in
                    self?.closeBar()
                    self?.action?(action)
                }
                button.toolTip = [label, keyLabel?(action) ?? ""].joined(separator: "  ")
            }
            view.addSubview(button)
            cursor += cell
            return button
        }
        if !tile.floating {
            _ = command(L("设为主窗口", "Primary"), "rectangle.split.2x1.fill", .primary)
            _ = command(focused ? L("退出专注", "Exit focus") : L("专注", "Focus"),
                        focused ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right", .focus)
        }
        if let first = others.first {
            let b = command(others.count == 1 ? L("下一屏", "Next screen") : L("移至屏幕", "Move to"),
                            "display.2", nil)
            b.toolTip = others.map(destination).joined(separator: "\n")
            b.invoke = { [weak self, weak b] in
                guard let self, let b else { return }
                if others.count == 1 {
                    self.closeBar()
                    self.sendTo?(first)
                    return
                }
                self.menuOpen = true
                let menu = NSMenu()
                for key in others {
                    let item = menu.addItem(withTitle: self.destination(key), action: #selector(Effects.chooseScreen(_:)), keyEquivalent: "")
                    item.target = self
                    item.representedObject = key
                }
                menu.popUp(positioning: nil, at: .zero, in: b)
                self.menuOpen = false
                self.closeBar()
            }
        }
        if option {
            _ = command(L("始终悬浮", "Always float"), "pin", .alwaysFloat)
        } else {
            _ = command(tile.floating ? L("平铺", "Tile") : L("悬浮", "Float"),
                        tile.floating ? "square.grid.2x2" : "rectangle.on.rectangle", .float)
        }
        if stacked { addChips(tile, to: view) }
        let p = bar ?? Overlay(view, interactive: true, level: .floating)
        if bar != nil { p.contentView = view }
        p.hasShadow = true
        let x = min(max(bounds.minX + 6, gripRect.midX - width/2), bounds.maxX - width - 6)
        // Open into the tile where the menu bar leaves no space overhead.
        let above = gripRect.maxY + size.height <= bounds.maxY
        let y = above ? gripRect.maxY - 2 : gripRect.minY + 2 - size.height
        p.position(CGRect(origin: CGPoint(x: x.rounded(), y: y.rounded()), size: size))
        p.orderFrontRegardless()
        bar = p
    }

    private var orderedDisplays: [String] {
        screens.keys.sorted { a, b in
            guard let x = screens[a], let y = screens[b] else { return a < b }
            if x.minX != y.minX { return x.minX < y.minX }
            if x.minY != y.minY { return x.minY < y.minY }
            return a < b
        }
    }

    private func destination(_ key: String) -> String {
        var name = names[key] ?? key
        let matches = orderedDisplays.filter { names[$0] == name }
        if matches.count > 1, let i = matches.firstIndex(of: key) { name += " " + String(i + 1) }
        guard let available = room[key] else { return name }
        if available > 0 { return name + "  ·  " + String(available) + L(" 个空位", " free") }
        return name + "  ·  " + (stackOnMove ? L("加入堆叠", "Stack on top") : L("交换窗口", "Swap windows"))
    }

    @objc private func chooseScreen(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        sendTo?(key)
    }

    private func addChips(_ tile: EffectTile, to view: NSView) {
        guard let front = tile.windows.first else { return }
        let width = view.bounds.width
        let byID = Dictionary(tile.windows.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let windows = markOrders[front.id]?.compactMap { byID[$0] } ?? tile.windows
        let selected = windows.firstIndex { $0.id == front.id } ?? 0
        let perPage = min(windows.count, max(1, Int((width - 70) / 104)))
        let chipWidth = (width - 70) / CGFloat(perPage)
        let range = EffectLayout.chipRange(count: windows.count, selected: selected, capacity: perPage)
        for (i, w) in windows[range].enumerated() {
            let app = NSRunningApplication(processIdentifier: w.pid)
            let id = w.id
            let siblings = windows.filter { $0.bundle == w.bundle }
            var label = w.app
            if siblings.count > 1, let j = siblings.firstIndex(where: { $0.id == id }) {
                label = String(j + 1) + " · " + label
            }
            let chip = BarButton(CGRect(x: 35 + CGFloat(i) * chipWidth, y: 8, width: chipWidth-2, height: 31),
                                 label: label, icon: app?.icon, chip: true, selected: id == front.id)
            chip.toolTip = label
            chip.invoke = { [weak self] in self?.select?(id) }
            chip.remove = { [weak self] in self?.close?(id) }
            chip.drag = { [weak self] end in self?.dragChip(id, finished: end) }
            chip.scroll = { [weak self] amount in
                guard let self, abs(amount) > 0.2 else { return }
                let now = ProcessInfo.processInfo.systemUptime
                guard now - self.lastScroll >= 0.28 else { return }
                self.lastScroll = now
                self.action?(amount > 0 ? .stackPrevious : .stackNext)
            }
            view.addSubview(chip)
        }
        for forward in [false, true] {
            let b = BarButton(CGRect(x: forward ? width-33 : 6, y: 8, width: 27, height: 31),
                              label: "", icon: NSImage(systemSymbolName: forward ? "chevron.right" : "chevron.left", accessibilityDescription: nil))
            let action: Action = forward ? .stackNext : .stackPrevious
            let name = forward ? L("下一个", "Next") : L("上一个", "Previous")
            b.toolTip = name + " · \(selected + 1)/\(windows.count)  " + (keyLabel?(action) ?? "")
            b.setAccessibilityLabel(name)
            b.invoke = { [weak self] in self?.action?(action) }
            view.addSubview(b)
        }
    }

    private func dragChip(_ id: WID, finished: Bool) {
        dragging = !finished
        let point = pointerAX()
        let tile = tiles.first { !$0.floating && $0.frame.contains(point) && !$0.windows.contains(where: { $0.id == id }) }
        if finished {
            highlight(nil, text: "")
            closeBar()
            if tile != nil { drop?(id, point) }
        } else {
            highlight(tile?.frame, text: L("移到这里", "Move here"))
        }
    }
}
