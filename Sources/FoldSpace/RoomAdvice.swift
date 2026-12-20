import AppKit
import SwiftUI

/// Simulate the exact arrangement we will apply, including all windows behind
/// the visible stack members. Never recommend a choice that displaces another
/// app because its learned minimum no longer fits.
enum RoomProposal {
    static func smaller(_ board: Board, for id: WID, float: Bool, fits: (Board) -> Bool) -> Board? {
        guard let slot = board.index(id), board.stacks.count > 1 else { return nil }
        var main = board
        if slot != 0 { main.swap(id, main.stacks[0].front) }
        main.stacks[0].front = id
        for count in stride(from: board.stacks.count - 1, through: 1, by: -1) {
            var trial = main
            trial.adjust(to: count, float: float)
            if trial.fronts.first == id && fits(trial) { return trial }
        }
        return nil
    }

    static func anchor(window: CGRect, area: CGRect, card: CGSize, top: CGFloat) -> CGRect {
        let x = max(area.minX + 6, min(window.midX - card.width / 2, area.maxX - card.width - 6))
        let y = max(area.minY + 6, min(window.minY + 42, area.maxY - card.height - 6))
        return CGRect(x: x.rounded(), y: (top - y - card.height).rounded(), width: card.width, height: card.height)
    }
}

private final class AdvicePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        animationBehavior = .none
        collectionBehavior = [.transient, .ignoresCycle, .moveToActiveSpace]
        level = .floating
        isReleasedWhenClosed = false
    }
}

private struct AdviceOffer: Equatable {
    let id: WID
    let pid: pid_t
    let bundle: String
    let app: String
    let source: Display
    let destinations: [Display]
    let reduced: Board?
}

private enum AdviceChoice { case keep, mute, move(String), reduce }

private struct AdviceCard: View {
    let offer: AdviceOffer
    let act: (AdviceChoice) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                if let icon = NSRunningApplication(processIdentifier: offer.pid)?.icon {
                    Image(nsImage: icon).resizable().frame(width: 32, height: 32)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(offer.app).font(.headline).lineLimit(1)
                    Text(L("窗口需要更多空间", "This window needs more room")).font(.callout).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                Button { act(.keep) } label: { Image(systemName: "xmark.circle.fill").font(.title3) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help(L("关闭", "Close"))
            }
            if let first = offer.destinations.first {
                if offer.destinations.count == 1 {
                    Button { act(.move(first.key)) } label: {
                        Label(L("移至屏幕", "Move to") + " · " + first.name, systemImage: "display").lineLimit(1)
                    }
                } else {
                    Menu(L("移至屏幕", "Move to")) {
                        ForEach(offer.destinations.indices, id: \.self) { i in
                            let d = offer.destinations[i]
                            Button(String(i + 1) + " · " + d.name) { act(.move(d.key)) }
                        }
                    }
                }
            }
            if let b = offer.reduced {
                Button { act(.reduce) } label: {
                    Label(L("本屏平铺数量", "Windows on this display") + " · " + String(b.limit),
                          systemImage: "rectangle.split.2x1")
                }
                .buttonStyle(.borderedProminent)
                .help(L("设为主窗口", "Primary"))
            }
            Divider()
            HStack {
                Button(L("此应用不再提示", "Don't show for this app")) { act(.mute) }
                    .buttonStyle(.link).font(.caption)
                Spacer()
                Button(L("保持悬浮", "Keep floating")) { act(.keep) }
            }
        }
        .padding(14)
        .frame(width: 316)
        .fixedSize(horizontal: false, vertical: true)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(.primary.opacity(0.12), lineWidth: 1))
    }
}

final class RoomAdvice: ObservableObject {
    private let defaults: UserDefaults
    private let mutedKey = "roomAdvice.muted"
    private let datesKey = "roomAdvice.days"
    @Published private(set) var muted: [String]
    private var panel: AdvicePanel?
    private var active: AdviceOffer?
    private var timer: Timer?
    private var remaining = 0

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.muted = defaults.stringArray(forKey: mutedKey) ?? []
    }

    /// Keep only bundle IDs and the dates on which prompts were displayed.
    private func dates(on day: Date) -> [String: Date] {
        let dates = defaults.dictionary(forKey: datesKey) as? [String: Date] ?? [:]
        return dates.filter { Calendar.current.isDate($0.value, inSameDayAs: day) }
    }

    func showAgain(_ bundle: String) {
        muted.removeAll { $0 == bundle }
        defaults.set(muted, forKey: mutedKey)
    }

    func hide() {
        timer?.invalidate()
        timer = nil
        panel?.orderOut(nil)
        panel = nil
        active = nil
    }

    private func proposal(_ w: LiveWindow, model: Manager) -> AdviceOffer? {
        guard model.noRoom.contains(w.id), !muted.contains(w.bundle),
              let source = model.screens.first(where: { model.board($0).index(w.id) != nil }),
              model.clean[source.context] == nil, model.focused[source.context] == nil else { return nil }
        func fits(_ b: Board, _ d: Display) -> Bool {
            d.geometry(model.prefs).frames(count: b.stacks.count, minimums: model.minimums(for: b)).count == b.stacks.count
        }
        let reduced = RoomProposal.smaller(model.board(source), for: w.id, float: model.prefs.overflowFloat) { fits($0, source) }
        let destinations = model.screens.filter { d in
            guard d.key != source.key, model.clean[d.context] == nil, model.focused[d.context] == nil else { return false }
            var trial = model.board(d)
            trial.adjust(to: d.limit(model.prefs), float: model.prefs.overflowFloat)
            guard trial.stacks.count < trial.limit else { return false }
            trial.add(w.id, active: nil, preferMain: model.prefs.newMain, float: model.prefs.overflowFloat)
            return fits(trial, d)
        }
        return AdviceOffer(id: w.id, pid: w.pid, bundle: w.bundle, app: w.app,
                           source: source, destinations: destinations, reduced: reduced)
    }

    func update(model: Manager) {
        guard model.running, !model.noRoom.isEmpty, !model.switcher.isVisible, model.pendingSetup == nil,
              !model.access.fullScreenActive, let top = NSScreen.screens.first?.frame.maxY else { hide(); return }
        let now = Date()
        var shown = dates(on: now)
        let ids = [model.current].compactMap { $0 } + model.ordered
        guard let w = ids.lazy.compactMap({ model.windows[$0] }).first(where: { w in
            guard model.noRoom.contains(w.id), !self.muted.contains(w.bundle),
                  shown[w.bundle] == nil || (self.active?.id == w.id && self.active?.pid == w.pid),
                  let d = model.screens.containing(w.frame), model.clean[d.context] == nil else { return false }
            // Don't draw a background window's suggestion on top of the user's
            // current work, particularly while No Peek is enabled.
            return model.current == w.id || (!model.dim && model.frontScreen?.key != d.key)
        }), let offer = proposal(w, model: model) else { hide(); return }

        let isNew = active?.id != w.id || active?.pid != w.pid
        if isNew { hide() }
        let p = panel ?? AdvicePanel()
        if active != offer {
            active = offer
            let card = AdviceCard(offer: offer) { [weak self, weak model] choice in
                guard let self, let model, self.active == offer else { return }
                self.hide()
                guard model.running, let current = model.windows[offer.id], current.pid == offer.pid,
                      current.bundle == offer.bundle else { return }
                switch choice {
                case .keep: break
                case .mute:
                    if !self.muted.contains(offer.bundle) { self.muted.append(offer.bundle) }
                    self.defaults.set(self.muted, forKey: self.mutedKey)
                case .move(let key):
                    if let target = self.proposal(current, model: model)?.destinations.first(where: { $0.key == key }) {
                        model.transfer(offer.id, target: target)
                    }
                case .reduce:
                    guard let latest = self.proposal(current, model: model), latest.source.context == offer.source.context,
                          let trial = latest.reduced, trial.limit == offer.reduced?.limit else { return }
                    model.boards[latest.source.context] = trial
                    model.choose(latest.source, count: trial.limit)
                    model.activate(offer.id)
                }
            }
            let host = NSHostingView(rootView: card)
            p.contentView = host
            p.setContentSize(host.fittingSize)
        }
        let frame = RoomProposal.anchor(window: w.frame, area: offer.source.area, card: p.frame.size, top: top)
        if p.frame != frame { p.setFrame(frame, display: true) }
        guard isNew else { return }
        panel = p
        p.orderFrontRegardless()
        shown[w.bundle] = now
        defaults.set(shown, forKey: datesKey)
        // The first snapshot may have preceded centering the window.
        model.schedule(0.15)
        remaining = 28
        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] timer in
            guard let self, let panel = self.panel else { timer.invalidate(); return }
            guard !panel.frame.contains(NSEvent.mouseLocation), NSEvent.pressedMouseButtons == 0 else { return }
            self.remaining -= 1
            if self.remaining <= 0 { self.hide() }
        }
        RunLoop.main.add(t, forMode: .default)
        timer = t
    }
}

struct RoomAdviceSettings: View {
    private let model: Manager
    @ObservedObject private var advice: RoomAdvice
    init(model: Manager) {
        self.model = model
        self.advice = model.roomAdvice
    }

    var body: some View {
        if !advice.muted.isEmpty {
            Section(L("已关闭空间提示的应用", "Apps with size notices turned off")) {
                ForEach(advice.muted, id: \.self) { bundle in
                    HStack {
                        Text(model.appName(bundle)).lineLimit(1)
                        Spacer()
                        Button(L("重新提示", "Show again")) { advice.showAgain(bundle) }
                    }
                }
            }
        }
    }
}
