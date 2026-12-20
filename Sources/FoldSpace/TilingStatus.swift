import AppKit

enum TilingIntent: Equatable {
    case disable, needsPermission, begin, resume
    static func resolve(enable: Bool, trusted: Bool, ready: Bool) -> Self {
        if !enable { return .disable }
        if !trusted { return .needsPermission }
        return ready ? .resume : .begin
    }
}

struct TilingReport: Equatable {
    var matched = 0
    var eligible = 0
    var included = 0
    var cells = 0
    var placed = 0
    var aligned = 0
    var rejected = 0
    var failedReads = 0
    var serverUnavailable = false
    var denied = false
    var tooLarge = 0

    enum State { case unavailable, permission, unreadable, none, fixed, excluded, rejected, constrained, ready }
    var state: State {
        if denied { return .permission }
        if serverUnavailable { return .unavailable }
        if matched == 0 { return failedReads == 0 ? .none : .unreadable }
        if eligible == 0 { return .fixed }
        if included == 0 { return .excluded }
        if rejected > 0 { return .rejected }
        if tooLarge > 0 { return .constrained }
        return .ready
    }

    var detail: String {
        switch state {
        case .permission: return L("系统拒绝了窗口访问，请重新检查辅助功能权限。","macOS denied window access. Recheck Accessibility.")
        case .unavailable: return L("无法读取当前桌面，请切回普通桌面重试。","Can't read the desktop. Return to a normal desktop and retry.")
        case .unreadable: return L("应用没有响应窗口读取请求，请稍后重试。","Window queries timed out. Try again shortly.")
        case .none: return L("未找到普通窗口。请打开两个访达窗口，退出全屏模式。","No regular windows. Open two Finder windows outside full screen.")
        case .fixed: return L("当前窗口不支持移动或调整尺寸。","These windows cannot be moved or resized.")
        case .excluded: return L("窗口已排除或设为悬浮。请检查「应用」设置。","All windows are excluded or floating. Check Apps settings.")
        case .rejected: return String(rejected) + L(" 个窗口未按目标位置就位"," windows did not reach their target frames")
        case .constrained: return String(tooLarge) + L(" 个窗口因尺寸限制已悬浮"," windows floated because of size limits")
        case .ready:
            if included == 1 { return L("当前只有一个可平铺窗口。再开一个普通窗口即可分屏。","Only one window can tile. Open a second regular window to split the screen.") }
            if cells == 1 { return L("窗口正叠放在同一格，请提高上限或移出堆叠。","Windows share one tile. Increase the limit or unstack a window.") }
            return placed > 0 ? L("已重新平铺","Windows retiled") : L("窗口已就位","Already in place")
        }
    }

    static func reached(_ actual:CGRect, _ goal:CGRect) -> Bool {
        abs(actual.minX-goal.minX)<2 && abs(actual.minY-goal.minY)<2 &&
        abs(actual.width-goal.width)<3 && abs(actual.height-goal.height)<3
    }
}

extension Manager {
    var tilingEnabled: Bool { ready && trusted && prefs.enabled }

    /// The setup tour and the switches used to disagree. A direct request to
    /// start from the panel or Settings is also a valid way to finish setup.
    func setTilingEnabled(_ enabled: Bool) {
        switch TilingIntent.resolve(enable:enabled,trusted:recheckTrust(),ready:ready) {
        case .disable: prefs.enabled = false
        case .needsPermission: showAccess(); return
        case .begin:
            if finishWelcome() { dismissWelcome() }
            return
        case .resume: prefs.enabled = true
        }
        refresh()
    }

    func applyLayout(_ display:Display, layout:Layout? = nil, count:Int? = nil) {
        if !ready {
            if let layout { prefs.layout = layout }
            if let count { prefs.count = count }
        }
        choose(display,layout:layout,count:count)
        if !tilingEnabled { setTilingEnabled(true) }
        else { refresh() }
    }

    var statusHint: String? {
        if checkingWindows { return L("正在移动并核对两个测试窗口…","Checking two test windows…") }
        if !trusted { return L("授权后才能移动其他应用的窗口。","Allow Accessibility to move windows.") }
        if !ready { return L("布局已保存。点击开启后，当前桌面的窗口会自动排列。","Layout saved. Start tiling to arrange the current desktop.") }
        if stage { return L("请在控制中心关闭台前调度，平铺将自动恢复。","Turn off Stage Manager in Control Center to resume tiling.") }
        if !prefs.enabled { return nil }
        if report.state != .ready || report.included < 2 || report.cells < 2 { return report.detail }
        return nil
    }
}

extension Board {
    /// A deliberate two-pane action should separate the two frontmost eligible
    /// windows, even if the previous layout put them in the same stack.
    static func paired(frontToBack: [WID], floatingOverflow: Bool) -> Board {
        var pair = Board()
        pair.limit = 2
        var seen = Set<WID>()
        for id in frontToBack where seen.insert(id).inserted {
            if pair.stacks.count < 2 { pair.stacks.append(Stack(id)) }
            else if floatingOverflow { pair.waiting.append(id) }
            else { pair.insert(id,into:1,show:false,automatic:true) }
        }
        return pair
    }
}

extension Manager {
    func splitNow(_ d:Display, stackedVertically:Bool) {
        guard !checkingWindows else { return }
        var config = prefs
        let layout:Layout = stackedVertically ? .rows : .grid
        guard stackedVertically || !d.portrait else { return }
        config.plans[d.context] = ScreenPlan(layout:layout,count:2)
        guard d.limit(config) == 2 else {
            effects.notice(L("目标屏幕空间不足","Not enough room on that display"))
            return
        }
        pairRequest = d.context
        focused[d.context] = nil
        prefs = config
        if !tilingEnabled { setTilingEnabled(true) }
        else { refresh(force:true) }
    }
}
