import AppKit
import Foundation

extension Layout {
    var name: String {
        switch self {
        case .grid: return L("网格", "Grid")
        case .columns: return L("分列", "Columns")
        case .rows: return L("分行", "Rows")
        case .side: return L("侧栏", "Side")
        }
    }
}

struct FloatRule: Identifiable, Codable, Equatable {
    var id = UUID().uuidString
    let bundle: String
    let prefix: String
    func matches(_ title: String) -> Bool {
        !prefix.isEmpty && title.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix(prefix)
    }
}

struct ScreenPlan: Codable, Equatable {
    var layout: Layout? = nil
    var count: Int? = nil
    var splits = Splits()
}

struct Arrangement: Codable, Identifiable, Equatable {
    struct Scene: Codable, Equatable {
        var screen: String
        var name: String
        var plan: ScreenPlan
        var apps: [[String]]
    }
    var id = UUID().uuidString
    var name: String
    var scenes: [Scene]
    var bundles: Set<String> { Set(scenes.flatMap { $0.apps.flatMap { $0 } }) }
}

struct Preferences: Codable, Equatable {
    static let defaultExcluded: Set<String> = [
        "com.apple.ScreenContinuity", "com.apple.iphonesimulator", "com.apple.calculator", "com.apple.systempreferences",
        "com.apple.Stickies", "com.apple.clock", "com.apple.PhotoBooth", "com.apple.QuickTimePlayerX",
        "com.apple.Magnifier", "com.apple.DeskCam", "com.apple.DigitalColorMeter", "com.apple.screenshot.launcher",
        "com.apple.archiveutility", "com.apple.installer", "com.apple.IPAInstaller", "com.apple.MigrateAssistant",
        "com.apple.CaptiveNetworkAssistant", "com.apple.ProblemReporter"
    ]
    var enabled = true
    var appearance = 0
    var language = "system"
    var icon = 0
    var count = 3
    var layout = Layout.grid
    var ratio: CGFloat = 0.5
    var newMain = false
    var overflowFloat = false
    var transferStack = false
    var gap: CGFloat = 8
    var sameEdges = false
    var edges = [String: Edges]()
    var style = 0
    var thickness: CGFloat = 3
    var rgb: [CGFloat]?
    var color: NSColor {
        get {
            guard let rgb, rgb.count == 3 else { return .controlAccentColor }
            return NSColor(srgbRed: rgb[0], green: rgb[1], blue: rgb[2], alpha: 1)
        }
        set {
            if newValue == .controlAccentColor { rgb = nil }
            else if let c = newValue.usingColorSpace(.sRGB) { rgb = [c.redComponent,c.greenComponent,c.blueComponent] }
        }
    }
    var dimAmount: CGFloat = 0.5
    var blur = true
    var background = 0
    var quick = true
    var hover = false
    var excluded = defaultExcluded
    var rules = [FloatRule]()
    var learned = [String: CGSize]()
    var neverLearn = Set<String>()
    var countActivity = true
    var plans = [String: ScreenPlan]()
    var setups = [Arrangement]()
    var effectiveGap: CGFloat {
        switch style {
        case 1, 2: return max(gap, thickness)
        case 3: return max(gap, 4)
        default: return gap
        }
    }

    static func load() -> Self {
        guard let data = UserDefaults.standard.data(forKey: "config.v1"),
              let p = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return p
    }
    func save() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: "config.v1") }
    }
}

struct Display: Identifiable, Equatable {
    let key: String
    let name: String
    let area: CGRect
    let bounds: CGRect
    let space: UInt64
    var id: String { key }
    var portrait: Bool { bounds.height > bounds.width }
    var context: String { key + (portrait ? ".v." : ".h.") + String(space) }
    func plan(_ p: Preferences) -> ScreenPlan {
        var plan = p.plans[context] ?? ScreenPlan()
        plan.layout = plan.layout ?? (portrait ? .rows : p.layout)
        plan.count = plan.count ?? p.count
        return plan
    }
    func geometry(_ p: Preferences) -> Geometry {
        let plan = plan(p)
        return Geometry(area: area, layout: plan.layout ?? p.layout, gap: p.effectiveGap,
                        edges: p.edges[p.sameEdges ? "all" : key] ?? Edges(), ratio: p.ratio, splits: plan.splits, displaySize: bounds.size)
    }
    func limit(_ p: Preferences) -> Int { min(geometry(p).capacity, max(1, plan(p).count ?? p.count)) }

    static var mouse: CGPoint {
        let p = NSEvent.mouseLocation
        return CGPoint(x: p.x, y: (NSScreen.screens.first?.frame.height ?? 0) - p.y)
    }

    // The public workspace change notification does not carry a Space ID.
    // Resolve the optional read-only query at runtime. On unsupported OS builds
    // the preferences still work per physical display and orientation.
    private static let spaceID: (String) -> UInt64 = {
        typealias Connection = @convention(c) () -> Int32
        typealias Current = @convention(c) (Int32, CFString) -> UInt64
        guard let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY),
              let main = dlsym(handle, "SLSMainConnectionID"),
              let current = dlsym(handle, "SLSManagedDisplayGetCurrentSpace") else { return { _ in 0 } }
        let conn = unsafeBitCast(main, to: Connection.self)
        let lookup = unsafeBitCast(current, to: Current.self)
        return { lookup(conn(), $0 as CFString) }
    }()
    static func connected() -> [Display] {
        let list = NSScreen.screens
        let top = list.first?.frame.maxY ?? 0
        func cg(_ r: CGRect) -> CGRect { CGRect(x:r.minX,y:top - r.maxY,width:r.width,height:r.height) }
        return list.enumerated().map { i, s in
            let num = (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? UInt32(i)
            let uuid = CGDisplayCreateUUIDFromDisplayID(num).map { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String }
            let key = uuid ?? String(num)
            return Display(key: key, name: s.localizedName, area: cg(s.visibleFrame), bounds: cg(s.frame), space: spaceID(key))
        }
    }
}

extension Array where Element == Display {
    func containing(_ frame: CGRect) -> Display? {
        func area(_ d: Display) -> CGFloat {
            let r = frame.intersection(d.bounds)
            return r.isNull ? 0 : r.width * r.height
        }
        return self.max { area($0) < area($1) }
    }
    func at(_ point: CGPoint) -> Display? { first { $0.bounds.contains(point) } }
}

// Every stack keeps a fixed cycle order and an independently tracked front.
// A focus change must not shuffle the next/previous sequence.
struct Stack: Equatable {
    var ids: [WID]
    var front: WID
    init(_ id: WID) { ids = [id]; front = id }
    init(_ members: [WID], front: WID) { ids = members; self.front = front }
    var visibleFirst: [WID] {
        guard let i = ids.firstIndex(of: front) else { return ids }
        return Array(ids[i...] + ids[..<i])
    }
    mutating func replace(_ old: WID, with new: WID) {
        guard let i = ids.firstIndex(of: old) else { return }
        ids[i] = new
        if front == old { front = new }
    }
}

struct Board: Equatable {
    var stacks = [Stack]()
    var waiting = [WID]()
    var limit = 0
    // Only automatic overflow can reclaim a newly vacant tile. An explicit
    // stack (dragged by the user or restored by a setup) may leave space free.
    var overflow = Set<WID>()
    var ids: [WID] { stacks.flatMap(\.ids) + waiting }
    var fronts: [WID] { stacks.map(\.front) }
    func index(_ id: WID) -> Int? { stacks.firstIndex { $0.ids.contains(id) } }
    mutating func remove(_ id: WID, mru: [WID] = []) {
        overflow.remove(id)
        guard let i = index(id) else { waiting.removeAll { $0 == id }; return }
        stacks[i].ids.removeAll { $0 == id }
        if stacks[i].ids.isEmpty { stacks.remove(at: i); return }
        if stacks[i].front == id {
            let rest = stacks[i].ids
            stacks[i].front = mru.first(where: rest.contains) ?? rest[0]
        }
        if stacks[i].ids.allSatisfy(overflow.contains) { overflow.remove(stacks[i].front) }
    }
    mutating func insert(_ id: WID, into i: Int, show: Bool = true, automatic: Bool = false) {
        guard stacks.indices.contains(i) else { stacks.append(Stack(id)); return }
        if automatic { overflow.insert(id) }
        stacks[i].ids.append(id)
        if show { stacks[i].front = id }
    }
    mutating func replace(_ old: WID, with new: WID, at i: Int) {
        guard stacks.indices.contains(i), stacks[i].ids.contains(old) else { return }
        if overflow.remove(old) != nil { overflow.insert(new) }
        stacks[i].replace(old, with: new)
    }
    mutating func swap(_ a: WID, _ b: WID) {
        guard let x = index(a), let y = index(b), x != y else { return }
        let first = overflow.remove(a) != nil
        let second = overflow.remove(b) != nil
        if first { overflow.insert(b) }
        if second { overflow.insert(a) }
        stacks[x].replace(a, with: b)
        stacks[y].replace(b, with: a)
    }
    private mutating func collapseLast(float: Bool) {
        let last = stacks.removeLast()
        if float {
            overflow.subtract(last.ids)
            waiting.insert(contentsOf: last.visibleFirst, at: 0)
        } else {
            overflow.formUnion(last.ids)
            stacks[stacks.count-1].ids.append(contentsOf: last.visibleFirst)
        }
    }
    mutating func add(_ id: WID, active: WID?, preferMain: Bool, float: Bool) {
        if preferMain && !stacks.isEmpty {
            stacks.insert(Stack(id), at: 0)
            if stacks.count > limit { collapseLast(float: float) }
        } else if stacks.count < limit || stacks.isEmpty { stacks.append(Stack(id)) }
        else if float { waiting.append(id) }
        else { insert(id, into: active.flatMap(index) ?? stacks.count-1, automatic:true) }
    }
    mutating func adjust(to capacity: Int, float: Bool) {
        let n = max(1, capacity)
        while stacks.count > n { collapseLast(float:float) }
        while !waiting.isEmpty && stacks.count < n { stacks.append(Stack(waiting.removeFirst())) }
        if !float, !stacks.isEmpty, !waiting.isEmpty {
            overflow.formUnion(waiting)
            stacks[stacks.count-1].ids += waiting
            waiting.removeAll()
        }
        // Closing a single-window tile can leave several unrelated apps in
        // one stack. Refill even when the configured count hasn't changed.
        while stacks.count < n || float {
            guard let i = stacks.lastIndex(where: { $0.ids.count > 1 && $0.ids.contains(where: overflow.contains) })
                else { break }
            let visible = stacks[i].visibleFirst
            let hidden = visible.dropFirst()
            guard let auto = visible.first(where: overflow.contains) else { break }
            // Keep the active app in its current slot. A deliberate group
            // stays together if the overflow window is the only one to free.
            let id = hidden.first(where: overflow.contains) ??
                (visible.count == 2 ? visible[1] : auto)
            remove(id)
            if stacks.count < n { stacks.append(Stack(id)) }
            else { waiting.append(id) }
        }
        if n > limit {
            while stacks.count < n, let i = stacks.lastIndex(where: { $0.ids.count > 1 }) {
                let id = stacks[i].visibleFirst[1]
                remove(id)
                stacks.append(Stack(id))
            }
        }
        limit = n
    }
}

