import AppKit
import ApplicationServices

typealias WID = CGWindowID

/// A snapshot in WindowServer coordinates (origin at the upper left of the main display).
/// The AX handle stays in memory, and titles are requested only for tab view / float rules.
struct LiveWindow {
    let id: WID
    let pid: pid_t
    let bundle: String
    let app: String
    let frame: CGRect
    let eligible: Bool
    let minimized: Bool
    fileprivate let element: AXUIElement

    var title: String {
        AX.read(element, kAXTitleAttribute) as? String ?? ""
    }
}

private enum AX {
    // macOS has no public AX → CG window identifier conversion. Use the optional
    // system bridge to distinguish stacked windows with identical bounds. On OS
    // versions without it, match using public owner, bounds and front-to-back order.
    private typealias GetNumber = @convention(c) (AXUIElement, UnsafeMutablePointer<WID>) -> AXError
    private static let getNumber: GetNumber? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_AXUIElementGetWindow") else { return nil }
        return unsafeBitCast(symbol, to: GetNumber.self)
    }()

    static func number(_ element: AXUIElement) -> WID? {
        var id: WID = 0
        guard getNumber?(element, &id) == .success, id != 0 else { return nil }
        return id
    }

    static func read(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }

    /// One IPC round trip per window. Some third-party providers implement only
    /// individual reads; don't retry when a process is busy or no longer available.
    static func read(_ element: AXUIElement, _ names: [String]) -> [AnyObject]? {
        var values: CFArray?
        let status = AXUIElementCopyMultipleAttributeValues(element, names as CFArray, [], &values)
        if status == .notImplemented || status == .attributeUnsupported {
            return names.map { read(element, $0) ?? NSNull() }
        }
        guard status == .success, let values, CFArrayGetCount(values) == names.count else { return nil }
        return values as [AnyObject]
    }

    static func asElement(_ value: CFTypeRef?) -> AXUIElement? {
        guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    static func rect(_ values: [AnyObject]) -> CGRect? {
        var point = CGPoint.zero
        var size = CGSize.zero
        guard values.count >= 2,
              CFGetTypeID(values[0]) == AXValueGetTypeID(),
              CFGetTypeID(values[1]) == AXValueGetTypeID(),
              AXValueGetValue(values[0] as! AXValue, .cgPoint, &point),
              AXValueGetValue(values[1] as! AXValue, .cgSize, &size),
              point.x.isFinite, point.y.isFinite,
              size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0
        else { return nil }
        return CGRect(origin: point, size: size)
    }

    static func canSet(_ element: AXUIElement, _ name: String) -> Bool {
        var settable = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(element, name as CFString, &settable) == .success && settable.boolValue
    }

    @discardableResult
    static func set(_ element: AXUIElement, _ key: String, _ value: CFTypeRef) -> Bool {
        AXUIElementSetAttributeValue(element, key as CFString, value) == .success
    }
}

/// Aggregate counters only. No window names, titles, identifiers or contents.
struct WindowScanStats: Equatable {
    var visibleCount = 0
    var appCount = 0
    var axCount = 0
    var matchedCount = 0
    var eligibleCount = 0
    var readFailures = 0
    var writeFailures = 0
    var unmatchedCount = 0
    var fallbackCount = 0
    var serverUnavailable = false
    var apiDisabled = false
}

/// Decode individual records. Malformed metadata for one owner must not make
/// an otherwise healthy desktop appear empty.
struct WindowRow {
    let id: WID
    let pid: pid_t
    let frame: CGRect

    private static func identity(_ data: NSDictionary) -> (WID, pid_t)? {
        guard let id = (data[kCGWindowNumber] as? NSNumber)?.uint32Value, id != 0,
              let pid = (data[kCGWindowOwnerPID] as? NSNumber)?.int32Value,
              pid > 0, pid != getpid() else { return nil }
        return (id, pid)
    }

    static func decode(_ data: NSDictionary) -> WindowRow? {
        guard let (id, pid) = identity(data),
              (data[kCGWindowLayer] as? NSNumber)?.intValue == 0,
              (data[kCGWindowAlpha] as? NSNumber)?.doubleValue ?? 1 > 0,
              let bounds = data[kCGWindowBounds] as? NSDictionary,
              let frame = CGRect(dictionaryRepresentation: bounds),
              !frame.isEmpty, !frame.isInfinite,
              frame.origin.x.isFinite, frame.origin.y.isFinite,
              frame.width.isFinite, frame.height.isFinite else { return nil }
        return WindowRow(id: id, pid: pid, frame: frame)
    }

    static func visible() -> (rows: [WindowRow], ignored: Set<WID>)? {
        guard let list = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID
        ) else { return nil }
        var seen = Set<WID>()
        var rows: [WindowRow] = []
        var ignored = Set<WID>()
        for case let data as NSDictionary in list as NSArray {
            guard let (id, _) = identity(data), seen.insert(id).inserted else { continue }
            if let row = decode(data) { rows.append(row) }
            else { ignored.insert(id) }
        }
        return (rows, ignored)
    }
}

struct WindowHint {
    let number: WID?
    let previous: WID?
    let frame: CGRect

    static func isOrdinary(role: String?, subrole: String?, modal: Bool, hasControls: @autoclosure () -> Bool) -> Bool {
        guard role == kAXWindowRole, !modal else { return false }
        if subrole == kAXStandardWindowSubrole { return true }
        // Unlabelled third-party windows must still have normal controls.
        return (subrole == nil || subrole == "AXUnknown") && hasControls()
    }

    /// Reserve exact IDs before considering geometry. AX may also enumerate
    /// hidden tabs, and two different windows can share exactly the same frame.
    static func match(_ hints: [WindowHint], rows: [WindowRow], owner: pid_t) -> [WID?] {
        let candidates = rows.filter { $0.pid == owner }
        var available = Set(candidates.map(\.id))
        var found = Array<WID?>(repeating: nil, count: hints.count)
        for (i, hint) in hints.enumerated() {
            if let id = hint.number, available.remove(id) != nil { found[i] = id }
        }
        guard !available.isEmpty else { return found }
        // The public fallback tolerates rounding, native toolbar offsets and
        // small differences in bounds, never a wholly unrelated on-screen frame.
        var pairs: [(index: Int, id: WID, score: CGFloat)] = []
        for (i, hint) in hints.enumerated() where found[i] == nil {
            for row in candidates where available.contains(row.id) {
                let a = hint.frame
                let b = row.frame
                let x = abs(a.minX-b.minX) + abs(a.maxX-b.maxX)
                let y = abs(a.minY-b.minY) + abs(a.maxY-b.maxY)
                guard x <= min(28, b.width * 0.10), y <= min(48, b.height * 0.15) else { continue }
                let score = x + y - (hint.previous == row.id ? 2 : 0)
                pairs.append((i, row.id, score))
            }
        }
        // Swift's stable ordering breaks ties by AX order and then CG z-order.
        for pair in pairs.sorted(by: { $0.score < $1.score }) where found[pair.index] == nil {
            if available.remove(pair.id) != nil { found[pair.index] = pair.id }
        }
        return found
    }
}

/// One bounded correction pass handles apps that shift their origin on resize,
/// constrain dimensions on the source monitor, or accept writes asynchronously.
enum WindowPlacement {
    enum Mutation: Equatable { case origin(CGPoint), size(CGSize) }

    static func perform(current: CGRect, target: CGRect, write: (Mutation) -> AXError,
                        read: () -> CGRect?) -> CGRect? {
        guard !target.isEmpty, !target.isInfinite, target.minX.isFinite, target.minY.isFinite,
              target.width.isFinite, target.height.isFinite else { return nil }
        if current == target { return current }
        var observed = current
        for pass in 0...1 {
            let size = observed.size != target.size
            let origin = observed.origin != target.origin
            var operations = [Mutation]()
            let shrink = observed.width > target.width || observed.height > target.height
            let sizeFirst = pass == 1 || shrink
            if size && sizeFirst { operations.append(.size(target.size)) }
            if origin { operations.append(.origin(target.origin)) }
            if size && !sizeFirst { operations.append(.size(target.size)) }
            for op in operations {
                let status = write(op)
                if status != .success {
                    // A timeout does not tell us whether the app acted. Never
                    // learn an artificial minimum size from an unsuccessful write.
                    if status == .cannotComplete, read() == target { return target }
                    return nil
                }
            }
            guard let actual = read() else { return nil }
            observed = actual
            if abs(actual.minX-target.minX) < 2, abs(actual.minY-target.minY) < 2,
               abs(actual.width-target.width) < 3, abs(actual.height-target.height) < 3 { break }
        }
        // A successful status followed by no movement is common during an
        // animation. Only a pure shrink can legitimately stop at the exact
        // original frame due to a minimum size. Never learn a size from an
        // ignored move or growth request.
        if observed == current, target.origin != current.origin ||
            target.width > current.width || target.height > current.height {
            return nil
        }
        return observed
    }
}

/// Main-thread adapter. Notification handlers only enqueue a refresh, so a window
/// change during a move never re-enters the controller or mutates an in-flight scan.
final class WindowAccess {
    private(set) var scanStats = WindowScanStats()
    private var stale = Set<WID>()
    private var failedTargets: [WID: (pid_t, CGRect, TimeInterval)] = [:]
    var onChange: (() -> Void)?
    private(set) var focusedID: WID?
    private(set) var fullScreenFrame: CGRect?
    var fullScreenActive: Bool { fullScreenFrame != nil }
    var stageManager: Bool {
        CFPreferencesGetAppBooleanValue("GloballyEnabled" as CFString, "com.apple.WindowManager" as CFString, nil)
    }

    private var running = false
    private var observers: [pid_t: AXObserver] = [:]
    private var workspaceTokens: [NSObjectProtocol] = []
    private var pending: DispatchWorkItem?
    private var lastVisible: [LiveWindow] = []
    private var scanning = false
    private let workspace = NSWorkspace.shared
    private static let notifications = [
        kAXWindowCreatedNotification, kAXUIElementDestroyedNotification,
        kAXWindowMovedNotification, kAXWindowResizedNotification,
        kAXWindowMiniaturizedNotification, kAXWindowDeminiaturizedNotification,
        kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification
    ]

    func start() {
        guard !running, AXIsProcessTrusted() else { return }
        running = true
        let names = [
            NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didActivateApplicationNotification, NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification,
            NSWorkspace.didWakeNotification
        ]
        for name in names {
            workspaceTokens.append(workspace.notificationCenter.addObserver(
                forName: name, object: nil, queue: .main
            ) { [weak self] _ in self?.schedule() })
        }
        schedule()
    }

    func stop() {
        running = false
        pending?.cancel()
        pending = nil
        workspaceTokens.forEach { workspace.notificationCenter.removeObserver($0) }
        workspaceTokens.removeAll()
        for observer in observers.values { remove(observer) }
        observers.removeAll()
        lastVisible.removeAll()
        stale.removeAll()
        failedTargets.removeAll()
        scanStats = WindowScanStats()
        focusedID = nil
        fullScreenFrame = nil
    }

    deinit { stop() }

    private func schedule() {
        guard running, pending == nil else { return }
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.running else { return }
            self.pending = nil
            self.onChange?()
        }
        pending = item
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(35), execute: item)
    }

    private func remove(_ observer: AXObserver) {
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }

    private func observe(_ app: AXUIElement, pid: pid_t) {
        guard running, observers[pid] == nil else { return }
        var result: AXObserver?
        let status = AXObserverCreate(pid, { _, _, _, reference in
            guard let reference else { return }
            Unmanaged<WindowAccess>.fromOpaque(reference).takeUnretainedValue().schedule()
        }, &result)
        guard status == .success, let observer = result else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        var registered = false
        for name in Self.notifications {
            let error = AXObserverAddNotification(observer, app, name as CFString, context)
            if error == .success { registered = true }
            if error == .cannotComplete || error == .invalidUIElement { break }
        }
        guard registered else { return }
        observers[pid] = observer
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }

    private func applications(onlyPID: pid_t? = nil) -> [NSRunningApplication] {
        if let pid = onlyPID {
            guard pid > 0, pid != getpid(), let app = NSRunningApplication(processIdentifier: pid),
                  !app.isTerminated else { return [] }
            return [app]
        }
        return workspace.runningApplications.filter {
            $0.processIdentifier != getpid() && !$0.isTerminated && $0.isFinishedLaunching &&
            $0.activationPolicy == .regular
        }
    }

    /// Only the explicit diagnostic helper can use the single-owner path.
    /// Apply that scope before requesting any accessibility attributes.
    func scan(onlyPID: pid_t? = nil) -> [LiveWindow] {
        guard !scanning else { return lastVisible.filter { onlyPID == nil || $0.pid == onlyPID } }
        guard AXIsProcessTrusted() else {
            stop()
            scanStats.apiDisabled = true
            return []
        }
        scanning = true
        defer { scanning = false }
        scanStats = WindowScanStats()
        stale.removeAll()
        focusedID = nil
        fullScreenFrame = nil
        guard let snapshot = WindowRow.visible() else {
            scanStats.serverUnavailable = true
            lastVisible.removeAll()
            return []
        }
        let rows = snapshot.rows.filter { onlyPID == nil || $0.pid == onlyPID }
        scanStats.visibleCount = rows.count
        let apps = applications(onlyPID: onlyPID)
        let pids = Set(apps.map(\.processIdentifier))
        for pid in observers.keys.filter({ !pids.contains($0) }) {
            if let old = observers.removeValue(forKey: pid) { remove(old) }
        }
        let byOwner = Dictionary(grouping: rows, by: \.pid)
        let previous = Dictionary(grouping: lastVisible, by: \.pid)
        var found: [WID: LiveWindow] = [:]
        let frontPID = workspace.frontmostApplication?.processIdentifier
        for app in apps where !app.isHidden {
            let pid = app.processIdentifier
            guard let candidates = byOwner[pid] else { continue }
            scanStats.appCount += 1
            // The helper probe must demonstrate a fresh AX read, never a cached window.
            let windows = readWindows(app, candidates: candidates, previous: onlyPID == nil ? (previous[pid] ?? []) : [],
                                      frontmost: pid == frontPID, minimized: false, ignored: snapshot.ignored)
            for window in windows { found[window.id] = window }
            if scanStats.apiDisabled { break }
        }
        lastVisible = rows.compactMap { found[$0.id] }
        failedTargets = failedTargets.filter { found[$0.key]?.pid == $0.value.0 }
        scanStats.matchedCount = lastVisible.count
        scanStats.eligibleCount = lastVisible.filter(\.eligible).count
        return lastVisible
    }

    /// Also include apps with all their windows in the Dock. The switcher
    /// inventory must not overwrite diagnostics about the active desktop.
    func minimized() -> [LiveWindow] {
        guard AXIsProcessTrusted(), !scanning else { return [] }
        scanning = true
        let stats = scanStats
        defer { scanning = false; scanStats = stats }
        var seen = Set(lastVisible.map(\.id))
        return applications().filter { !$0.isHidden }.flatMap {
            readWindows($0, candidates: [], previous: [], frontmost: false, minimized: true)
        }.filter { seen.insert($0.id).inserted }
    }

    private func readWindows(_ app: NSRunningApplication, candidates: [WindowRow], previous: [LiveWindow],
                             frontmost: Bool, minimized: Bool, ignored: Set<WID> = []) -> [LiveWindow] {
        let pid = app.processIdentifier
        let root = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(root, 0.15)

        // Prefer the single public AXWindows attribute. Some providers return
        // an error placeholder for this array inside a multi-attribute request.
        var inventory: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(root, kAXWindowsAttribute as CFString, &inventory)
        var handles = (inventory as? [AnyObject])?.compactMap { AX.asElement($0) } ?? []
        if status != .success {
            scanStats.readFailures += 1
            if status == .apiDisabled { scanStats.apiDisabled = true; return [] }
        }
        var result: [LiveWindow] = []
        func retainBusyWindow(_ old: LiveWindow) {
            guard let row = candidates.first(where: { $0.id == old.id }),
                  !result.contains(where: { $0.id == old.id }) else { return }
            // Preserve membership through one busy provider, using current CG
            // geometry. Never write to this handle until a fresh AX read works.
            stale.insert(old.id)
            result.append(LiveWindow(id: old.id, pid: pid, bundle: old.bundle, app: old.app,
                                     frame: row.frame, eligible: old.eligible, minimized: false, element: old.element))
        }
        if status == .cannotComplete {
            previous.forEach(retainBusyWindow)
            return result
        }
        let focused = frontmost ? AX.asElement(AX.read(root, kAXFocusedWindowAttribute)) : nil
        if !minimized {
            if let focused, !handles.contains(where: { CFEqual($0, focused) }) { handles.insert(focused, at: 0) }
            if handles.isEmpty, let main = AX.asElement(AX.read(root, kAXMainWindowAttribute)) { handles = [main] }
            if !handles.isEmpty { observe(root, pid: pid) }
        }
        scanStats.axCount += handles.count
        let bundle = app.bundleIdentifier ?? app.executableURL?.lastPathComponent ?? "pid.\(pid)"
        let name = app.localizedName ?? bundle
        let attributes = [kAXPositionAttribute, kAXSizeAttribute, kAXRoleAttribute, kAXSubroleAttribute,
                          kAXMinimizedAttribute, "AXFullScreen", kAXModalAttribute]
        var hints: [WindowHint] = []
        var elements: [(ref: AXUIElement, focused: Bool, old: LiveWindow?)] = []
        for window in handles {
            AXUIElementSetMessagingTimeout(window, 0.12)
            let old = previous.first { CFEqual($0.element, window) }
            let number = AX.number(window)
            if let number, ignored.contains(number) { continue }
            guard var values = AX.read(window, attributes) else {
                scanStats.readFailures += 1
                if let old { retainBusyWindow(old) }
                continue
            }
            if AX.rect(values) == nil || values[2] as? String == nil {
                for i in 0...2 { values[i] = AX.read(window, attributes[i]) ?? NSNull() }
            }
            guard let frame = AX.rect(values), let role = values[2] as? String else {
                scanStats.readFailures += 1
                continue
            }
            let isFocused = focused.map { CFEqual($0, window) } ?? false
            if values[5] as? Bool == true {
                if isFocused { fullScreenFrame = frame }
                continue
            }
            guard (values[4] as? Bool ?? false) == minimized,
                  WindowHint.isOrdinary(role: role, subrole: values[3] as? String, modal: values[6] as? Bool == true,
                    hasControls: AX.asElement(AX.read(window, kAXCloseButtonAttribute)) != nil &&
                                 AX.asElement(AX.read(window, kAXMinimizeButtonAttribute)) != nil)
            else { continue }
            if minimized {
                // A minimized AX element has no on-screen row. This temporary
                // ID is used only in the switcher and never for placement.
                let id = number ?? (WID(truncatingIfNeeded: CFHash(window)) | 0x8000_0000)
                result.append(LiveWindow(id: id, pid: pid, bundle: bundle, app: name, frame: frame,
                                         eligible: false, minimized: true, element: window))
                continue
            }
            hints.append(WindowHint(number: number, previous: old?.id, frame: frame))
            elements.append((window, isFocused, old))
        }
        let matches = WindowHint.match(hints, rows: candidates.filter { !stale.contains($0.id) }, owner: pid)
        for (i, match) in matches.enumerated() {
            guard let id = match else { scanStats.unmatchedCount += 1; continue }
            let (window, isFocused, old) = elements[i]
            if hints[i].number != id { scanStats.fallbackCount += 1 }
            if isFocused { focusedID = id }
            let eligible = (old?.id == id && old?.eligible == true && failedTargets[id] == nil) ||
                (AX.canSet(window, kAXPositionAttribute) && AX.canSet(window, kAXSizeAttribute))
            result.append(LiveWindow(id: id, pid: pid, bundle: bundle, app: name, frame: hints[i].frame,
                                     eligible: eligible, minimized: false, element: window))
        }
        if frontmost, focused == nil, !fullScreenActive, bundle != "com.apple.finder" {
            focusedID = candidates.first { matches.contains($0.id) }?.id
        }
        return result
    }

    func currentFrame(_ window: LiveWindow) -> CGRect? {
        guard !stale.contains(window.id), !scanStats.apiDisabled,
              let state = AX.read(window.element, [kAXPositionAttribute, kAXSizeAttribute]) else {
            return nil
        }
        if let frame = AX.rect(state) { return frame }
        guard let position = AX.read(window.element, kAXPositionAttribute),
              let size = AX.read(window.element, kAXSizeAttribute) else { return nil }
        return AX.rect([position, size])
    }

    @discardableResult
    func place(_ window: LiveWindow, frame: CGRect) -> CGRect? {
        guard window.eligible, !window.minimized, !stale.contains(window.id), !scanStats.apiDisabled else { return nil }
        let now = ProcessInfo.processInfo.systemUptime
        // Back off repeated event-driven writes only. The isolated diagnostic
        // helper schedules a bounded set of retries on its own.
        if running, let (pid, target, until) = failedTargets[window.id], pid == window.pid, target == frame, now < until {
            scanStats.writeFailures += 1
            return nil
        }
        let target = window.element
        guard let state = AX.read(target, [kAXPositionAttribute, kAXSizeAttribute,
                                            kAXMinimizedAttribute, "AXFullScreen", kAXModalAttribute]),
              state[2] as? Bool != true, state[3] as? Bool != true, state[4] as? Bool != true,
              let current = AX.rect(state) ?? currentFrame(window) else {
            scanStats.readFailures += 1
            failedTargets[window.id] = (window.pid, frame, now + 0.8)
            return nil
        }
        let actual = WindowPlacement.perform(current: current, target: frame, write: { op in
            let key: String
            let value: AXValue?
            switch op {
            case .size(var size):
                key = kAXSizeAttribute
                value = AXValueCreate(.cgSize, &size)
            case .origin(var point):
                key = kAXPositionAttribute
                value = AXValueCreate(.cgPoint, &point)
            }
            guard let value else { return .illegalArgument }
            let error = AXUIElementSetAttributeValue(target, key as CFString, value)
            if error == .apiDisabled { self.scanStats.apiDisabled = true }
            return error
        }, read: { self.currentFrame(window) })
        if actual == nil {
            scanStats.writeFailures += 1
            failedTargets[window.id] = (window.pid, frame, now + 0.8)
        } else {
            failedTargets[window.id] = nil
        }
        return actual
    }

    func activate(_ window: LiveWindow) {
        guard !stale.contains(window.id), !scanStats.apiDisabled,
              let app = NSRunningApplication(processIdentifier: window.pid), !app.isTerminated else { return }
        if app.isHidden { app.unhide() }
        if window.minimized { AX.set(window.element, kAXMinimizedAttribute, kCFBooleanFalse) }
        AX.set(window.element, kAXMainAttribute, kCFBooleanTrue)
        app.activate(options: [])
        AXUIElementPerformAction(window.element, kAXRaiseAction as CFString)
        schedule()
    }

    /// Use the normal close control so the owner handles any save confirmation.
    @discardableResult
    func close(_ window: LiveWindow) -> Bool {
        guard !stale.contains(window.id), !scanStats.apiDisabled,
              let button = AX.asElement(AX.read(window.element, kAXCloseButtonAttribute)) else { return false }
        AXUIElementSetMessagingTimeout(button, 0.3)
        guard AX.read(button, kAXEnabledAttribute) as? Bool != false else { return false }
        let pressed = AXUIElementPerformAction(button, kAXPressAction as CFString) == .success
        if pressed { schedule() }
        return pressed
    }
}
