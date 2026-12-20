import Foundation

/// Window positions are enough to recognize native tab changes. Don't retain
/// document names or pointers to other apps in the layout state.
struct WindowFootprint {
    let pid: pid_t
    let frame: CGRect
    func matches(_ other: Self?) -> Bool {
        guard let other, other.pid == pid else { return false }
        return abs(frame.minX - other.frame.minX) < 2 && abs(frame.minY - other.frame.minY) < 2 &&
            abs(frame.width - other.frame.width) < 2 && abs(frame.height - other.frame.height) < 2
    }
}

struct ReturnSlot {
    let screen: String
    let index: Int
    let sibling: WID?
    let date: Date
    var automatic = false
    var owner: pid_t?
    var order = 0
}

extension Board {
    /// Reconcile a single display. This is deliberately independent of the AX
    /// calls so a busy app or a change of front window cannot reorder all tiles.
    mutating func reconcile(members: [WID], display d: Display, prefs: Preferences,
                            old: [WID: WindowFootprint], live: [WID: WindowFootprint],
                            current: WID?, previous: WID?, recent: [WID],
                            suspended: inout [WID: ReturnSlot]) -> [WID: WID] {
        let initial = limit == 0
        let present = Set(members)
        let original = stacks
        var seen = Set(ids)
        var added = members.filter { seen.insert($0).inserted }
        var replacements: [WID: WID] = [:]
        for id in ids where !present.contains(id) {
            if let i = index(id), live[id] == nil {
                if let k = added.firstIndex(where: { old[id]?.matches(live[$0]) == true }) {
                    let newID = added.remove(at:k)
                    replace(id,with:newID,at:i)
                    replacements[id] = newID
                    suspended.removeValue(forKey:newID)
                    continue
                }
                // Hiding an app can remove several windows in one scan.
                // Remember positions before any earlier tiles collapsed.
                let position = original.firstIndex { $0.ids.contains(id) } ?? i
                let group = original[position].ids
                let sibling = group.first(where:present.contains) ?? group.first
                suspended[id] = ReturnSlot(screen:d.context,index:position,
                    sibling:sibling == id ? nil : sibling,date:Date(),
                    automatic:overflow.contains(id) || (group.count > 1 &&
                        group.allSatisfy { $0 == id || overflow.contains($0) }),
                    owner:old[id]?.pid,order:group.firstIndex(of:id) ?? 0)
            }
            remove(id,mru:recent)
        }
        adjust(to:d.limit(prefs),float:prefs.overflowFloat)
        if !initial, let id = current, added.contains(id) {
            added.removeAll { $0 == id }
            added.append(id)
        }
        if added.count > 1 && !suspended.isEmpty {
            func rank(_ id: WID) -> (Int, Int) {
                guard let slot = suspended[id], slot.screen == d.context,
                      slot.owner == nil || slot.owner == live[id]?.pid else { return (.max, .max) }
                return (slot.index,slot.order)
            }
            added.sort { rank($0) < rank($1) }
        }
        for id in added {
            if let slot = suspended.removeValue(forKey:id), slot.screen == d.context,
               slot.owner == nil || slot.owner == live[id]?.pid {
                if let n = slot.sibling, let j = index(n) { insert(id,into:j,automatic:slot.automatic) }
                else if stacks.count < limit { stacks.insert(Stack(id),at:min(slot.index,stacks.count)) }
                else if prefs.overflowFloat { waiting.append(id) }
                else { insert(id,into:min(slot.index,stacks.count-1),automatic:true) }
            } else {
                add(id,active:previous,preferMain:!initial && prefs.newMain,float:prefs.overflowFloat)
            }
        }
        if let id = current, let i = index(id) { stacks[i].front = id }
        return replacements
    }

    /// Temporary presentation arrangement, without touching the regular board.
    /// A newly activated member of a stack gets its own slot while space permits.
    func presenting(_ ids: Set<WID>) -> Board {
        let visible = (stacks.flatMap(\.visibleFirst) + waiting).filter(ids.contains)
        var result = Board()
        result.limit = max(1,limit)
        for id in visible {
            if result.stacks.count < result.limit { result.stacks.append(Stack(id)) }
            else { result.insert(id, into:result.limit-1,show:false) }
        }
        return result
    }
}

/// Try the complete layout first. If a learned size prevents it, first
/// remove a single constrained window, preserving the rest of its stack.
/// Keep an explicit mapping to the original slots for shortcuts and previews.
struct Placement {
    var groups: [Stack]
    var rects: [CGRect]
    var slots: [CGRect]
    var floating: Set<WID> = []

    init(_ board: Board, geometry: Geometry, minimums: [WID: CGSize]) {
        func layout(_ input: [Stack]) -> [CGRect] {
            let limits = input.map { stack in
                stack.ids.reduce(CGSize.zero) { size,id in
                    let m = minimums[id] ?? .zero
                    return CGSize(width:max(size.width,m.width),height:max(size.height,m.height))
                }
            }
            return geometry.frames(count:input.count,minimums:limits)
        }
        var remaining = board
        var rejected = Set<WID>()
        // An app learned on a larger display may exceed even a single
        // full-size tile. Don't sacrifice other windows while testing it.
        if !minimums.isEmpty, let full = geometry.frames(count:1).first {
            for id in board.stacks.flatMap(\.ids) {
                guard let size = minimums[id], size.width > full.width || size.height > full.height else { continue }
                remaining.remove(id)
                rejected.insert(id)
            }
        }
        var output = layout(remaining.stacks)
        while output.isEmpty && !remaining.stacks.isEmpty {
            let constrained = remaining.stacks.reversed().flatMap { $0.ids.reversed() }.filter {
                (minimums[$0] ?? .zero) != .zero
            }
            var solved = false
            for id in constrained {
                var trial = remaining
                trial.remove(id)
                let rects = layout(trial.stacks)
                if !rects.isEmpty {
                    rejected.insert(id)
                    remaining = trial
                    output = rects
                    solved = true
                    break
                }
            }
            if solved { break }
            if let id = constrained.max(by:{ a,b in
                let x = minimums[a] ?? .zero, y = minimums[b] ?? .zero
                return x.width + x.height < y.width + y.height
            }) {
                remaining.remove(id)
                rejected.insert(id)
            } else if let last = remaining.stacks.popLast() {
                rejected.formUnion(last.ids)
            }
            output = layout(remaining.stacks)
        }
        groups = remaining.stacks
        rects = output
        floating = rejected
        slots = board.stacks.map { original in
            guard let i = remaining.stacks.firstIndex(where:{ original.ids.contains($0.front) }) else { return .null }
            return output[i]
        }
    }
}
