import AppKit
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

enum Page: String, CaseIterable {
    case overview, general, layout, docks, highlight, focus, mouse, keyboard, apps, setups, activity, about

    fileprivate var info: (title: String, detail: String, symbol: String, tint: Color) {
        switch self {
        case .overview: return (L("功能导览", "Discover"), L("预览窗口操作", "Preview the controls"), "sparkles", .indigo)
        case .general: return (L("通用", "General"), L("启动、语言与外观", "Startup, language, appearance"), "gearshape.fill", .gray)
        case .layout: return (L("布局", "Layout"), L("分屏、比例与间距", "Tiles, proportions and gaps"), "rectangle.split.2x2.fill", .blue)
        case .docks: return (L("屏幕边距", "Docks and bars"), L("为工具栏留出空间", "Reserve space at the edges"), "inset.filled.rectangle", .teal)
        case .highlight: return (L("高亮", "Highlight"), L("窗口边框与柔光", "Borders and glow"), "square.dashed", .purple)
        case .focus: return (L("专注", "Focus"), L("防窥与演示模式", "Privacy and presentation"), "moon.fill", .indigo)
        case .mouse: return (L("鼠标", "Mouse"), L("快捷操作与悬停激活", "Quick actions and hover"), "cursorarrow", .pink)
        case .keyboard: return (L("键盘", "Keyboard"), L("快捷键与速查表", "Shortcuts and cheat sheet"), "keyboard.fill", .gray)
        case .apps: return (L("应用", "Apps"), L("排除、悬浮与最小尺寸", "Exclusions, floating and size"), "square.stack.3d.up.fill", .orange)
        case .setups: return (L("工作场景", "Setups"), L("保存与恢复窗口组合", "Save and restore workspaces"), "square.grid.2x2.fill", .cyan)
        case .activity: return (L("使用统计", "Activity"), L("本周分屏记录", "Tiling this week"), "chart.bar.fill", .green)
        case .about: return (L("关于", "About"), L("版本与隐私", "Version and privacy"), "info.circle.fill", .gray)
        }
    }

    fileprivate func matches(_ query: String) -> Bool {
        let terms: String
        switch self {
        case .overview: terms = L("演示 教程", "Demo guide") + " " + L("验证分屏", "Test tiling")
        case .general: terms = L("自动平铺 登录 图标 辅助功能 权限 主题 浅色 深色 欢迎", "Automatic tiling login icon accessibility access theme light dark welcome")
        case .layout: terms = L("主窗口 网格 分栏 分行 侧栏 新窗口 堆叠 窗口数量 显示器 跨屏", "Main window grid columns rows side new windows stack count display overflow move")
        case .docks: terms = L("边缘 预留 屏幕 顶部 底部", "Edges reserve display top bottom")
        case .highlight: terms = L("颜色 粗细 轮廓", "Color thickness outline")
        case .focus: terms = L("暗度 模糊 背景 纯净空间 放大", "Dim blur background clean space no peek")
        case .mouse: terms = L("拖动 交换 调节大小 指针", "Drag swap resize pointer")
        case .keyboard: terms = L("冲突 前缀 组合键 重置", "Conflict prefix key combinations reset")
        case .apps: terms = L("规则 学习 忽略 浮动 对话框", "Rules learn ignore float dialog")
        case .setups: terms = L("桌面 打开 应用方案", "Desktop open arrangement")
        case .activity: terms = L("次数 节省 时间 数据", "Count saved time data")
        case .about: terms = "FoldSpace"
        }
        if query.isEmpty { return true }
        let features = TourItem.allCases.filter { $0.page == self }.map { $0.meta.0 }
        let shortcuts = self == .keyboard ? Action.allCases.map(\.hotkeyName) : []
        return ([rawValue, info.title, info.detail, terms] + features + shortcuts)
            .joined(separator: " ").localizedCaseInsensitiveContains(query)
    }
}

private let preferenceAccent = Color(red: 0.31, green: 0.36, blue: 0.90)

struct PreferencesView: View {
    @ObservedObject var model: Manager
    @State private var search = ""
    @State private var spotlight: TourItem?
    @FocusState private var searching: Bool

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 214)
                .background(.bar)
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(model.page.info.title).font(.system(size: 21, weight: .bold))
                    Spacer()
                    if !model.trusted {
                        Button { model.presentAccess() } label: {
                            Label(L("允许辅助功能", "Allow Accessibility"), systemImage: "lock.open")
                        }
                    }
                }
                .padding(.horizontal, 22)
                .frame(height: 58)
                Divider()
                ScrollViewReader { proxy in
                    content.frame(maxWidth: .infinity, maxHeight: .infinity)
                        .task(id: spotlight) {
                            guard let spotlight, spotlight.page == model.page else { return }
                            // Let the destination form create its rows before scrolling.
                            try? await Task.sleep(for: .milliseconds(75))
                            guard !Task.isCancelled else { return }
                            proxy.scrollTo(spotlight, anchor: .center)
                        }
                }
            }
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(minWidth: 800, minHeight: 560)
        .tint(preferenceAccent)
        .onChange(of: model.page) { _, _ in searching = false }
        .onExitCommand { if !search.isEmpty { search = "" } else { NSApp.keyWindow?.performClose(nil) } }
    }

    @ViewBuilder private var content: some View {
        switch model.page {
        case .overview:
            FeatureTour(model: model, hotkeys: model.hotkeys) { item in
                spotlight = item
                search = ""
                model.page = item.page
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                    if spotlight == item { withAnimation { spotlight = nil } }
                }
            }
        case .keyboard: KeyboardSettings(hotkeys: model.hotkeys, spotlight: spotlight?.page == .keyboard ? spotlight?.meta.3 : nil)
        case .setups: SetupView(model: model, spotlight: spotlight == .setups)
        case .general: GeneralPreferences(model: model, spotlight: spotlight)
        case .layout: LayoutPreferences(model: model, spotlight: spotlight)
        case .docks: EdgePreferences(model: model, spotlight: spotlight)
        case .apps: AppPreferences(model: model, spotlight: spotlight)
        case .activity: ActivityPreferences(model: model)
        case .focus, .highlight, .mouse:
            InteractionPreferences(model: model, spotlight: spotlight).id(model.page)
        case .about:
            Form {
                Section {
                    VStack(spacing: 8) {
                        Image(nsImage: appIcon(model.prefs.icon)).resizable().frame(width: 92, height: 92)
                        Text("FoldSpace").font(.title.bold())
                        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
                        Text(L("版本", "Version") + " " + version).foregroundStyle(.secondary)
                        Text(L("自动管理 Mac 上的窗口布局", "Automatic window tiling for macOS"))
                    }.frame(maxWidth: .infinity).padding(.vertical)
                }
                Section(L("本版更新", "What’s new")) {
                    Label(L("返回应用会自动复查辅助功能权限。", "Accessibility is checked again when you return to the app."), systemImage: "lock.open")
                    Label(L("可用两个临时窗口验证分屏。", "Test tiling with two temporary windows."), systemImage: "rectangle.split.2x1")
                    Button(L("验证分屏", "Test tiling")) { model.runWindowCheck() }.disabled(model.checkingWindows)
                }
                Section(L("本机隐私", "Privacy on this Mac")) {
                    Label(L("辅助功能用于识别和调整窗口。无需录屏权限。", "Accessibility identifies and arranges windows. No screen recording is needed."), systemImage: "hand.raised")
                    Label(L("布局、规则和使用统计仅保存在本机。", "Layouts, rules and activity stay on this Mac."), systemImage: "internaldrive")
                    Label(L("永久悬浮规则会保存你确认的标题前缀。", "Permanent floating rules store the title prefix you confirm."), systemImage: "text.cursor")
                }
                Button(L("重新打开欢迎向导", "Open welcome tour")) { model.showWelcome() }
            }.formStyle(.grouped)
        }
    }

    private var sidebar: some View {
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(L("搜索设置", "Search settings"), text: $search).textFieldStyle(.plain).focused($searching)
                    .onSubmit {
                        if let first = Page.allCases.first(where: { $0.matches(search) }) {
                            model.page = first
                            searching = false
                        }
                    }
                if !search.isEmpty {
                    Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .buttonStyle(.plain).accessibilityLabel(L("清除搜索", "Clear search"))
                }
            }
            .padding(8)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 9))
            .padding(.horizontal, 12).frame(height: 54)
            ScrollView {
                LazyVStack(spacing: 2) {
                    let pages = Page.allCases.filter { $0.matches(search) }
                    if pages.isEmpty {
                        Text(L("未找到匹配的设置", "No matching settings")).foregroundStyle(.secondary).padding(.top)
                    }
                    ForEach(pages, id: \.self) { page in
                        let selected = model.page == page
                        Button { model.page = page } label: {
                            HStack(spacing: 10) {
                                Image(systemName: page.info.symbol)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 26, height: 26)
                                    .background(page.info.tint.gradient, in: RoundedRectangle(cornerRadius: 7))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(page.info.title).font(.system(size: 13, weight: .medium))
                                    Text(page.info.detail).font(.system(size: 11)).foregroundStyle(.secondary)
                                }.lineLimit(1).minimumScaleFactor(0.85)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 10).frame(height: 43).contentShape(Rectangle())
                            .background(selected ? preferenceAccent.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 9))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }.padding(.horizontal, 9).padding(.bottom, 8)
            }
        }
        .background(Button("") { searching = true }.keyboardShortcut("f").hidden())
    }
}

// MARK: - Feature tour

enum TourItem: CaseIterable {
    case tile, layout, resize, stack, float, setups, border, focus, dim, clean, tab, primary, swap, hover, sheet
    case count, spacing, edges, quick, move, exclude

    var meta: (String, String, Page, Action?) {
        switch self {
        case .tile: return (L("自动填满空位", "Fill empty space automatically"), "rectangle.3.group", .general, .toggle)
        case .layout: return (L("切换分屏布局", "Change layouts"), "rectangle.split.2x2", .layout, .grid)
        case .resize: return (L("放大当前窗口", "Grow the active window"), "arrow.up.left.and.arrow.down.right", .layout, .grow)
        case .stack: return (L("切换同一格中的窗口", "Cycle through a stack"), "square.stack", .layout, .stackNext)
        case .float: return (L("让窗口悬浮", "Float a window"), "macwindow.on.rectangle", .apps, .float)
        case .setups: return (L("保存常用工作场景", "Save a workspace"), "square.grid.2x2", .setups, nil)
        case .border: return (L("突出当前窗口", "Highlight the active window"), "square.dashed", .highlight, nil)
        case .focus: return (L("专注于一个窗口", "Fill the screen with one window"), "arrow.up.left.and.down.right.magnifyingglass", .focus, .focus)
        case .dim: return (L("防窥模式", "No peek mode"), "eye.slash", .focus, .dim)
        case .clean: return (L("纯净空间", "Clean Space"), "rectangle.inset.filled", .focus, .clean)
        case .tab: return (L("查看并切换窗口", "Browse and switch windows"), "rectangle.on.rectangle.angled", .keyboard, .tab)
        case .primary: return (L("设为主窗口", "Make a window primary"), "rectangle.lefthalf.filled", .layout, .primary)
        case .swap: return (L("交换窗口", "Swap windows"), "arrow.left.arrow.right", .mouse, .right)
        case .hover: return (L("悬停激活窗口", "Activate windows on hover"), "cursorarrow", .mouse, nil)
        case .sheet: return (L("显示快捷键速查表", "Show the shortcut cheat sheet"), "keyboard", .keyboard, .cheat)
        case .count: return (L("每屏窗口上限", "Windows per screen"), "rectangle.3.group", .layout, .count2)
        case .spacing: return (L("间距", "Spacing"), "arrow.left.and.right", .layout, nil)
        case .edges: return (L("为工具栏留出空间", "Reserve space at the edges"), "inset.filled.rectangle", .docks, nil)
        case .quick: return (L("窗口上方显示快捷操作", "Quick actions above windows"), "ellipsis.rectangle", .mouse, nil)
        case .move: return (L("跨屏移动", "Move between displays"), "display.2", .mouse, .right)
        case .exclude: return (L("不参与平铺的应用", "Don’t tile these apps"), "rectangle.badge.minus", .apps, nil)
        }
    }
    var page: Page { meta.2 }
}

private struct FeatureTour: View {
    @ObservedObject var model: Manager
    @ObservedObject var hotkeys: Hotkeys
    var navigate: (TourItem) -> Void
    @State private var sample: TourItem = .tile

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 22) {
                AnimatedWindowSketch(item: sample).id(sample).frame(width: 199, height: 112)
                VStack(alignment: .leading, spacing: 7) {
                    Text(sample.meta.0).font(.title3.weight(.semibold))
                    Text(L("将指针移到下方功能上预览，点按打开对应设置。", "Hover over a feature below to preview it. Click to open its settings."))
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 24).padding(.vertical, 16)
            Divider()
            HStack(spacing: 12) {
                Image(systemName: "rectangle.split.2x1").font(.title2).foregroundStyle(preferenceAccent)
                VStack(alignment: .leading, spacing: 3) {
                    if model.trusted, let hint = model.statusHint {
                        Text(hint).fontWeight(.medium)
                    }
                    Text(L("需要辅助功能权限。仅移动两个临时测试窗口，保留现有窗口位置。", "Requires Accessibility. Only the two test windows move. Your windows stay in place."))
                        .foregroundStyle(.secondary)
                }.font(.callout).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if model.trusted && !model.tilingEnabled && !model.stage {
                    Button(L("开启自动平铺", "Start tiling")) { model.setTilingEnabled(true) }
                        .disabled(model.checkingWindows)
                }
                Button(L("验证分屏", "Test tiling")) { model.runWindowCheck() }.disabled(model.checkingWindows)
                    .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 24).padding(.vertical, 12)
            .background(preferenceAccent.opacity(0.05))
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 17) {
                    group(L("排列窗口", "Arrange"), [.tile, .layout, .resize, .stack, .float, .setups, .count, .spacing, .edges, .exclude])
                    group(L("专注工作", "Focus"), [.border, .focus, .dim, .clean])
                    group(L("快速切换", "Get around"), [.tab, .primary, .swap, .hover, .quick, .move, .sheet])
                }.padding(20)
            }
        }
    }

    private func group(_ title: String, _ items: [TourItem]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.headline)
            VStack(spacing: 0) {
                ForEach(items, id: \.self) { item in
                    Button { navigate(item) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: item.meta.1).frame(width: 20).foregroundStyle(preferenceAccent)
                            Text(item.meta.0)
                            Spacer()
                            if let action = item.meta.3 {
                                Text(hotkeys.label(action)).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                            }
                            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 13).frame(height: 39).contentShape(Rectangle())
                        .background(item == sample ? preferenceAccent.opacity(0.10) : .clear)
                    }
                    .buttonStyle(.plain)
                    .onHover { inside in if inside { sample = item } }
                    if item != items.last { Divider().padding(.leading, 43) }
                }
            }
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(.quaternary, lineWidth: 0.7))
        }
    }
}

/// A single before/after demonstration on hover, with no timer running at rest.
struct AnimatedWindowSketch: View {
    let item: TourItem
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @State private var finished = false
    @State private var replay = 0

    var body: some View {
        let after = reducedMotion || finished
        WindowSketch(item: item, style: item == .border && after ? 1 : 0,
                     tint: .cyan, thickness: 3, before: !after)
            .overlay(alignment: .bottomTrailing) {
                if !reducedMotion && finished {
                    Button { replay += 1 } label: {
                        Image(systemName: "arrow.clockwise").font(.caption.bold()).foregroundStyle(.white)
                            .frame(width: 23, height: 23).background(.black.opacity(0.68), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help(L("重播演示", "Replay demo"))
                    .accessibilityLabel(L("重播演示", "Replay demo"))
                    .padding(5)
                }
            }
            .task(id: replay) {
                guard !reducedMotion else { return }
                finished = false
                try? await Task.sleep(for: .milliseconds(450))
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 0.52)) { finished = true }
            }
    }
}

private struct WindowSketch: View {
    var item: TourItem
    var style = 0
    var tint = preferenceAccent
    var thickness: CGFloat = 2
    var dim: CGFloat = 0.55
    var blur = true
    var cleanColor: Color = .gray
    var before = false
    var active: Int {
        if item == .stack { return before ? 1 : 0 }
        return (!before && (item == .hover || item == .tab || item == .primary)) ? 1 : 0
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.15, green: 0.25, blue: 0.53), .indigo, .purple.opacity(0.7)], startPoint: .topLeading, endPoint: .bottomTrailing)
            if item == .clean && !before { cleanColor }
            if item == .move { Color.black.opacity(0.7).frame(width: 7) }
            if item == .edges && !before {
                HStack { Color.blue.frame(width: 20); Spacer() }
            }
            GeometryReader { geo in
                ForEach(0..<3, id: \.self) { i in
                    let r = frame(i, geo.size)
                    tile(i, r.size)
                        .position(x: r.midX, y: r.midY)
                        .zIndex(i == active ? 2 : 0)
                        .opacity(visible(i) ? 1 : 0)
                }
            }.padding(8)
            if item == .hover { Image(systemName: "cursorarrow").foregroundStyle(.black).offset(x: before ? -32 : 30, y: -12) }
            if item == .quick && !before {
                HStack(spacing: 7) {
                    ForEach(["scope", "rectangle.lefthalf.filled", "square.stack", "xmark"], id: \.self) { icon in
                        Image(systemName: icon).font(.caption2.bold())
                    }
                }.foregroundStyle(.white).padding(6).background(.black.opacity(0.88), in: Capsule())
                    .offset(x: -37, y: -40)
            }
            if item == .sheet && !before {
                RoundedRectangle(cornerRadius: 7).fill(.black.opacity(0.78)).frame(width: 85, height: 52)
                    .overlay(Image(systemName: "keyboard").font(.largeTitle).foregroundStyle(.white))
            }
            if item == .tab && before {
                HStack(spacing: 6) {
                    ForEach(0..<3, id: \.self) { i in
                        Image(systemName: ["doc.text.fill", "bubble.left.and.bubble.right.fill", "photo.fill"][i])
                            .frame(width: 32, height: 28).foregroundStyle(.white)
                            .background(i == 1 ? Color.indigo : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                    }
                }.padding(6).background(.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 9))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).stroke(.white.opacity(0.18), lineWidth: 1))
        .accessibilityHidden(true)
    }

    private func visible(_ i: Int) -> Bool {
        if before { return true }
        if item == .clean || item == .focus { return i == active }
        if item == .tile || item == .count { return i != 1 }
        return true
    }

    private func frame(_ i: Int, _ size: CGSize) -> CGRect {
        let w = size.width, h = size.height
        if item == .move {
            let left = i == 0 || (before && i == 1)
            let full = before ? i == 2 : i == 0
            return CGRect(x: left ? 0 : w / 2 + 6, y: full || i == 0 || (!before && i == 1) ? 0 : h / 2 + 2,
                          width: w / 2 - 6, height: full ? h : h / 2 - 2)
        }
        if before && (item == .setups || item == .layout) {
            let k = CGFloat(i)
            return CGRect(x: k * w * 0.15, y: k * h * 0.12, width: w * 0.69, height: h * 0.74)
        }
        if before && item != .stack {
            if i == 0 { return CGRect(x: 0, y: 0, width: 0.54 * w - 2, height: h) }
            return CGRect(x: 0.54 * w + 2, y: i == 1 ? 0 : h / 2 + 2, width: 0.46 * w - 2, height: h / 2 - 2)
        }
        let x = (item == .resize ? 0.66 : item == .layout || item == .count ? 0.50 : 0.54) * w
        if item == .focus || item == .clean { return CGRect(origin: .zero, size: size) }
        if (item == .float || item == .exclude) && i == 0 {
            if item == .exclude { return CGRect(x: w * 0.56, y: h * 0.45, width: w * 0.40, height: h * 0.49) }
            return CGRect(x: w * 0.16, y: h * 0.15, width: w * 0.68, height: h * 0.70)
        }
        if item == .float || item == .exclude || item == .tile || item == .stack || item == .count {
            let right = item == .float || item == .exclude ? i == 1 : i == 2
            return CGRect(x: right ? x + 2 : 0, y: 0, width: (right ? w - x : x) - 2, height: h)
        }
        if item == .setups { return CGRect(x: CGFloat(i) * w / 3, y: 0, width: w / 3 - 3, height: h) }
        let pos = (item == .swap || item == .primary) && i < 2 ? 1 - i : i
        let left: CGFloat = item == .edges ? 18 : 0
        let padding: CGFloat = item == .spacing ? 4 : 0
        let rect = pos == 0 ? CGRect(x: left, y: 0, width: x - 2 - left, height: h)
            : CGRect(x: x + 2, y: pos == 1 ? 0 : h / 2 + 2, width: w - x - 2, height: h / 2 - 2)
        return rect.insetBy(dx: padding, dy: padding)
    }

    private func tile(_ i: Int, _ size: CGSize) -> some View {
        let color: Color = [.indigo, .teal, .orange][i]
        let dimmed = !before && item == .dim && i != active
        let bordered = style == 2 || (i == active && (style == 1 || item == .tab || item == .hover))
        return VStack(spacing: 0) {
            HStack(spacing: 2) {
                ForEach(0..<3, id: \.self) { _ in Circle().fill(.white.opacity(0.75)).frame(width: 3, height: 3) }
                Spacer()
                if item == .stack && i == active {
                    Capsule().fill(.orange).frame(width: 11, height: 3)
                    Capsule().fill(.orange.opacity(0.65)).frame(width: 5, height: 3)
                }
            }.padding(.horizontal, 5).frame(height: 10).background(color)
            Image(systemName: ["doc.text.fill", "bubble.left.and.bubble.right.fill", "photo.fill"][i])
                .font(.system(size: min(size.height * 0.32, 22)))
                .foregroundStyle(color)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: size.width, height: size.height)
        .background(Color(white: 0.97))
        .blur(radius: dimmed && blur ? 2.5 : 0)
        .overlay(.black.opacity(dimmed ? dim : 0))
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .overlay(RoundedRectangle(cornerRadius: 5).stroke(bordered ? tint : .clear, lineWidth: thickness))
        .overlay(alignment: .top) {
            if style == 3 && i == active {
                Capsule().fill(tint).frame(height: 3).shadow(color: tint, radius: 4).shadow(color: tint, radius: 6)
            }
        }
        .shadow(color: .black.opacity(0.18), radius: 4, y: 2)
    }
}

private extension View {
    func spotlight(_ highlight: Bool) -> some View {
        background(RoundedRectangle(cornerRadius: 6).fill(preferenceAccent.opacity(highlight ? 0.15 : 0)).padding(-5))
    }
}

// MARK: - General and layout

private struct GeneralPreferences: View {
    @ObservedObject var model: Manager
    let spotlight: TourItem?
    @State private var login = SMAppService.mainApp.status
    @State private var loginError: String?
    @State private var changingLogin = false

    private func setLogin(_ enabled: Bool) {
        changingLogin = true
        loginError = nil
        Task { @MainActor in
            defer { login = SMAppService.mainApp.status; changingLogin = false }
            do {
                if enabled { try SMAppService.mainApp.register() }
                else { try await SMAppService.mainApp.unregister() }
            } catch { loginError = error.localizedDescription }
        }
    }

    var body: some View {
        Form {
            Section {
                Toggle(L("自动平铺窗口", "Automatic tiling"), isOn: Binding(
                    get: { model.tilingEnabled }, set: { model.setTilingEnabled($0) }
                )).spotlight(spotlight == .tile).id(TourItem.tile)
                if let hint = model.statusHint {
                    Label(hint, systemImage: model.trusted ? "info.circle" : "lock").foregroundStyle(.secondary)
                }
                Toggle(L("登录时打开", "Open at login"), isOn: Binding(get: { login == .enabled }, set: setLogin))
                    .disabled(changingLogin)
                LabeledContent(L("登录项", "Login items")) {
                    Button(L("打开系统设置…", "Open System Settings…")) { SMAppService.openSystemSettingsLoginItems() }
                }
                if login == .requiresApproval {
                    Text(L("请在系统设置的登录项中允许 FoldSpace。", "Allow FoldSpace in Login Items in System Settings.")).foregroundStyle(.secondary)
                }
                if let loginError { Text(loginError).foregroundStyle(.orange).textSelection(.enabled) }
            }
            Section(L("外观", "Appearance")) {
                Picker(L("外观模式", "Theme"), selection: $model.prefs.appearance) {
                    Text(L("跟随系统", "System")).tag(0)
                    Text(L("浅色", "Light")).tag(1)
                    Text(L("深色", "Dark")).tag(2)
                }.pickerStyle(.segmented)
                Picker(L("语言", "Language"), selection: $model.prefs.language) {
                    Text(L("跟随系统", "System")).tag("system")
                    Text("简体中文").tag("zh-Hans")
                    Text("English").tag("en")
                    Text("Español").tag("es")
                    Text("日本語").tag("ja")
                    Text("한국어").tag("ko")
                }
                VStack(alignment: .leading) {
                    Text(L("应用图标", "App icon"))
                    HStack(spacing: 9) {
                        ForEach(0..<7, id: \.self) { i in
                            Button { model.prefs.icon = i } label: {
                                Image(nsImage: appIcon(i)).resizable().frame(width: 48, height: 48)
                                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(i == model.prefs.icon ? preferenceAccent : .clear, lineWidth: 2))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(L("图标", "Icon") + " " + String(i + 1))
                            .accessibilityAddTraits(i == model.prefs.icon ? .isSelected : [])
                        }
                    }.padding(.vertical, 3)
                }
            }
            Section(L("使用入门", "Getting started")) {
                LabeledContent(L("辅助功能权限", "Accessibility access")) {
                    if model.trusted { Label(L("已授权", "Granted"), systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
                    else { Button(L("前往授权…", "Grant access…")) { model.presentAccess() } }
                }
                LabeledContent(L("欢迎向导", "Welcome tour")) {
                    Button(L("打开向导", "Open tour")) { model.showWelcome() }
                }
            }
        }
        .formStyle(.grouped)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            login = SMAppService.mainApp.status
        }
    }
}

private struct LayoutPreferences: View {
    @ObservedObject var model: Manager
    let spotlight: TourItem?

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    ForEach(Layout.allCases, id: \.self) { layout in
                        layoutButton(layout)
                    }
                }.padding(.vertical, 3).id(TourItem.layout)
                Picker(L("主窗口比例", "Main window size"), selection: $model.prefs.ratio) {
                    Text("50%").tag(CGFloat(0.5))
                    Text("60%").tag(CGFloat(0.6))
                    Text("⅔").tag(CGFloat(2.0 / 3.0))
                }.pickerStyle(.segmented).spotlight(spotlight == .resize).id(TourItem.resize)
                Picker(L("每屏窗口上限", "Windows per screen"), selection: $model.prefs.count) {
                    ForEach(1...4, id: \.self) { Text(String($0)).tag($0) }
                }.pickerStyle(.segmented).spotlight(spotlight == .count).id(TourItem.count)
            } header: {
                Text(L("默认布局", "Default layout"))
            } footer: {
                Text(L("从菜单栏为单个屏幕设置的布局和数量优先。实际数量受屏幕和窗口尺寸限制。", "Menu bar choices for a display override these defaults. Screen and window sizes determine how many tiles fit."))
            }
            let customScreens = model.screens.filter { screen in
                guard let plan = model.prefs.plans[screen.context] else { return false }
                return plan.layout != nil || plan.count != nil || plan.splits != Splits()
            }
            if !customScreens.isEmpty {
                Section(L("单独设置的屏幕", "Display overrides")) {
                    ForEach(customScreens) { screen in
                        HStack(spacing: 10) {
                            Label(screen.name, systemImage: "display").lineLimit(1)
                            Spacer()
                            Text((screen.plan(model.prefs).layout ?? model.prefs.layout).name + " · " + String(screen.limit(model.prefs)))
                                .foregroundStyle(.secondary)
                            Button(L("使用默认布局", "Use defaults")) {
                                model.focused[screen.context] = nil
                                model.prefs.plans.removeValue(forKey: screen.context)
                            }
                        }
                    }
                }
            }
            Section(L("打开更多窗口", "Opening more windows")) {
                Picker(L("新窗口位置", "New windows"), selection: $model.prefs.newMain) {
                    Text(L("下一个空位", "Next free tile")).tag(false)
                    Text(L("主窗口位置", "Main tile")).tag(true)
                }.spotlight(spotlight == .primary).id(TourItem.primary)
                Picker(L("当前屏幕已满", "When the screen is full"), selection: $model.prefs.overflowFloat) {
                    Text(L("堆叠在当前窗口上", "Stack in the active tile")).tag(false)
                    Text(L("居中悬浮", "Float in the middle")).tag(true)
                }.spotlight(spotlight == .stack).id(TourItem.stack)
                Picker(L("移入已满的屏幕", "Moving to a full screen"), selection: $model.prefs.transferStack) {
                    Text(L("交换位置", "Swap places")).tag(false)
                    Text(L("堆叠在上方", "Stack on top")).tag(true)
                }
            }
            Section(L("间距", "Spacing")) {
                PointSlider(title: L("窗口与屏幕四周", "Windows and screen edges"), value: $model.prefs.gap, range: 0...24)
                    .spotlight(spotlight == .spacing).id(TourItem.spacing)
                if model.prefs.gap < model.prefs.effectiveGap {
                    Text(L("适配高亮效果后的间距", "Adjusted for highlighting") + "  " + String(Int(model.prefs.effectiveGap)) + " pt")
                        .foregroundStyle(.secondary)
                }
            }
        }.formStyle(.grouped)
    }

    private func layoutButton(_ layout: Layout) -> some View {
        let selected = layout == model.prefs.layout
        let sample = Geometry(area: CGRect(x: 0, y: 0, width: 1920, height: 1080), layout: layout, gap: 50, ratio: model.prefs.ratio)
        let rects = sample.frames(count: min(sample.capacity, 4))
        return Button { model.prefs.layout = layout } label: {
            VStack(spacing: 5) {
                GeometryReader { geo in
                    ForEach(rects.indices, id: \.self) { i in
                        let r = rects[i]
                        let sx = geo.size.width / sample.area.width
                        let sy = geo.size.height / sample.area.height
                        RoundedRectangle(cornerRadius: 3)
                            .fill((selected ? preferenceAccent : Color.secondary).opacity(i == 0 ? 0.95 : 0.42))
                            .frame(width: r.width * sx, height: r.height * sy)
                            .position(x: r.midX * sx, y: r.midY * sy)
                    }
                }.frame(height: 48)
                Text(layout.name).font(.callout.weight(.medium))
            }
            .padding(7)
            .background((selected ? preferenceAccent : Color.secondary).opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(selected ? preferenceAccent : .clear, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .spotlight(spotlight == .layout && selected)
    }
}

private struct PointSlider: View {
    let title: String
    @Binding var value: CGFloat
    let range: ClosedRange<CGFloat>
    var body: some View {
        HStack(spacing: 10) {
            Text(title)
            Spacer(minLength: 4)
            Slider(value: $value, in: range, step: 1).labelsHidden().frame(maxWidth: 238).accessibilityLabel(title)
            Text(String(Int(value)) + " pt").monospacedDigit().foregroundStyle(.secondary).frame(width: 50, alignment: .trailing)
        }
    }
}

// MARK: - Screen margins

private struct EdgePreferences: View {
    @ObservedObject var model: Manager
    let spotlight: TourItem?
    @State private var current: String?
    private var screen: Display? { model.screens.first(where: { $0.key == current }) ?? model.screens.first }
    private var key: String { model.prefs.sameEdges ? "all" : (screen?.key ?? "") }
    private var edges: Edges { model.prefs.edges[key] ?? Edges() }

    private func edge(_ path: WritableKeyPath<Edges, CGFloat>) -> Binding<CGFloat> {
        Binding(get: { edges[keyPath: path] }, set: { value in
            var update = edges
            update[keyPath: path] = value
            model.prefs.edges[key] = update
            if let screen { model.previewEdges(screen.key) }
        })
    }

    var body: some View {
        Form {
            if let screen {
                Section {
                    Picker(L("显示器", "Display"), selection: Binding(get: { screen.key }, set: { current = $0 })) {
                        ForEach(model.screens) { s in Text(s.name).tag(s.key) }
                    }
                    Toggle(L("所有屏幕使用相同边距", "Same on every display"), isOn: Binding(get: {
                        model.prefs.sameEdges
                    }, set: { value in
                        var p = model.prefs
                        if value { p.edges["all"] = edges }
                        p.sameEdges = value
                        model.prefs = p
                        model.previewEdges(screen.key)
                    }))
                }
                Section {
                    preview(screen.area.size).spotlight(spotlight == .edges).id(TourItem.edges)
                    PointSlider(title: L("顶部", "Top"), value: edge(\.top), range: 0...200)
                    PointSlider(title: L("底部", "Bottom"), value: edge(\.bottom), range: 0...200)
                    PointSlider(title: L("左侧", "Left"), value: edge(\.left), range: 0...200)
                    PointSlider(title: L("右侧", "Right"), value: edge(\.right), range: 0...200)
                    Button(L("清除预留空间", "Clear margins")) {
                        model.prefs.edges[key] = Edges()
                        model.previewEdges(screen.key)
                    }.disabled(edges == Edges())
                } header: {
                    Text(L("为第三方工具栏预留空间", "Reserve space for other docks and bars"))
                } footer: {
                    Text(L("系统菜单栏和程序坞占用的空间已自动扣除。", "The macOS menu bar and Dock are already accounted for."))
                }
            } else {
                Text(L("未检测到屏幕", "No display detected"))
            }
        }.formStyle(.grouped)
    }

    private func preview(_ size: CGSize) -> some View {
        let scale = min(260 / max(1, size.width), 132 / max(1, size.height))
        return HStack {
            Spacer()
            RoundedRectangle(cornerRadius: 4)
                .fill(Color(nsColor: .controlBackgroundColor))
                .overlay(Image(systemName: "display").font(.title2).foregroundStyle(.secondary))
                .padding(EdgeInsets(top: edges.top * scale, leading: edges.left * scale, bottom: edges.bottom * scale, trailing: edges.right * scale))
                .frame(width: size.width * scale, height: size.height * scale)
                .background(.blue.opacity(0.65))
                .clipShape(RoundedRectangle(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary, lineWidth: 3))
            Spacer()
        }.padding(.vertical, 6)
    }
}

// MARK: - Highlight, focus and mouse

private struct InteractionPreferences: View {
    @ObservedObject var model: Manager
    let spotlight: TourItem?
    @State private var cleanPreview = false

    var body: some View {
        Form {
            switch model.page {
            case .highlight: highlight
            case .focus: focus
            default: mouse
            }
        }.formStyle(.grouped)
    }

    @ViewBuilder private var highlight: some View {
        Section {
            WindowSketch(item: .border, style: model.prefs.style, tint: Color(nsColor: model.prefs.color), thickness: model.prefs.thickness / 1.5)
                .frame(width: 260, height: 132).frame(maxWidth: .infinity).padding(.vertical, 5)
            Picker(L("高亮方式", "Highlight"), selection: $model.prefs.style) {
                Text(L("无", "None")).tag(0)
                Text(L("当前窗口边框", "Active border")).tag(1)
                Text(L("所有窗口边框", "All borders")).tag(2)
                Text(L("当前窗口柔光", "Active glow")).tag(3)
            }.spotlight(spotlight == .border).id(TourItem.border)
            PointSlider(title: L("边框粗细", "Border thickness"), value: $model.prefs.thickness, range: 2...6)
                .disabled(![1, 2].contains(model.prefs.style))
        }
        Section(L("颜色", "Color")) {
            HStack(spacing: 10) {
                Button(L("系统强调色", "System accent")) { model.prefs.color = .controlAccentColor }
                ForEach([NSColor.systemBlue, .systemPurple, .systemPink, .systemOrange, .systemGreen, .systemTeal], id: \.self) { color in
                    Button { model.prefs.color = color } label: {
                        Circle().fill(Color(nsColor: color)).frame(width: 21, height: 21)
                    }.buttonStyle(.plain).accessibilityLabel(color.accessibilityName)
                }
            }
            ColorPicker(L("自定义颜色", "Custom color"), selection: Binding(
                get: { Color(nsColor: model.prefs.color) }, set: { model.prefs.color = NSColor($0) }
            ), supportsOpacity: false)
        }
    }

    @ViewBuilder private var focus: some View {
        Section {
            WindowSketch(item: cleanPreview ? .clean : .dim, dim: model.prefs.dimAmount, blur: model.prefs.blur,
                         cleanColor: [Color(white: 0.17), Color(white: 0.88), Color(white: 0.49)][safe: model.prefs.background] ?? .gray)
                .frame(width: 238, height: 116).frame(maxWidth: .infinity).padding(.vertical, 4)
            Toggle(isOn: Binding(get: { model.dim }, set: { value in
                if model.dim != value { model.perform(.dim) }
            })) {
                actionLabel(.dim)
            }.spotlight(spotlight == .dim).id(TourItem.dim)
            HStack {
                Text(L("调暗程度", "Dim amount"))
                Spacer()
                Slider(value: $model.prefs.dimAmount, in: 0.1...0.9, step: 0.05)
                    .frame(maxWidth: 235).labelsHidden().accessibilityLabel(L("调暗程度", "Dim amount"))
                Text(String(Int((model.prefs.dimAmount * 100).rounded())) + "%").monospacedDigit().frame(width: 42)
            }
            Toggle(L("模糊其他窗口", "Blur other windows"), isOn: $model.prefs.blur)
        } header: {
            Text(L("防窥模式", "No peek mode"))
        } footer: {
            Text(L("视觉遮罩仅辅助专注。共享屏幕前请检查实际画面。", "Dimming is a visual aid. Check what others can see before sharing."))
        }
        Section(L("纯净空间", "Clean Space")) {
            HStack {
                actionLabel(.clean)
                Spacer()
                Button(model.isClean ? L("还原桌面", "Restore desktop") : L("开启", "Start")) { model.perform(.clean) }
            }.spotlight(spotlight == .clean).id(TourItem.clean)
            Picker(L("背景", "Background"), selection: $model.prefs.background) {
                Text(L("石墨", "Graphite")).tag(0)
                Text(L("薄雾", "Mist")).tag(1)
                Text(L("岩石", "Stone")).tag(2)
            }.pickerStyle(.segmented)
        }.onHover { cleanPreview = $0 }
        Section {
            HStack {
                actionLabel(.focus)
                Spacer()
                Button(L("切换专注模式", "Toggle focus")) { model.perform(.focus) }
            }.spotlight(spotlight == .focus).id(TourItem.focus)
            Text(L("让当前窗口占满可用区域，再按一次还原。", "Fill the available screen with the active window. Repeat to restore."))
                .foregroundStyle(.secondary)
        }
    }

    private func actionLabel(_ action: Action) -> some View {
        HStack(spacing: 10) {
            Text(action.hotkeyName)
            Text(model.hotkeys.label(action)).foregroundStyle(.secondary).font(.callout)
        }
    }

    @ViewBuilder private var mouse: some View {
        Section {
            Toggle(L("窗口上方显示快捷操作", "Quick actions above windows"), isOn: $model.prefs.quick)
                .spotlight(spotlight == .quick).id(TourItem.quick)
            Toggle(L("悬停激活窗口", "Activate windows on hover"), isOn: $model.prefs.hover)
                .spotlight(spotlight == .hover).id(TourItem.hover)
        } footer: {
            Text(L("将指针停在窗口上方的短线上，即可打开快捷操作栏。", "Rest the pointer on the grip above a window to open the action bar."))
        }
        Section(L("拖动操作", "Dragging")) {
            LabeledContent(L("交换窗口", "Swap windows"), value: L("按住 ⌘ 拖到另一个窗口", "⌘-drag onto another window")).spotlight(spotlight == .swap).id(TourItem.swap)
            LabeledContent(L("加入堆叠", "Add to stack"), value: L("按住 ⌥⌘ 拖到另一格", "⌥⌘-drag onto another tile"))
            LabeledContent(L("联动缩放", "Resize neighbours"), value: L("拖动窗口之间的边缘", "Drag a shared edge"))
            LabeledContent(L("跨屏移动", "Move between displays"), value: L("拖到另一块屏幕", "Drag to another display"))
                .spotlight(spotlight == .move).id(TourItem.move)
        }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

// MARK: - App-specific rules

private struct AppPreferences: View {
    @ObservedObject var model: Manager
    let spotlight: TourItem?
    @State private var expanded = false
    @State private var showingPicker = false
    @State private var error: String?
    private var custom: [String] { model.prefs.excluded.subtracting(Preferences.defaultExcluded).sorted() }
    private var defaults: [String] { model.prefs.excluded.intersection(Preferences.defaultExcluded).sorted() }

    var body: some View {
        Form {
            Section(L("不参与平铺的应用", "Don’t tile these apps")) {
                Button { showingPicker = true } label: {
                    Label(L("从应用程序中选择…", "Choose from Applications…"), systemImage: "plus")
                }.spotlight(spotlight == .exclude).id(TourItem.exclude)
                if let error { Text(error).foregroundStyle(.orange) }
                ForEach(custom, id: \.self) { id in exclusion(id) }
                if !defaults.isEmpty {
                    DisclosureGroup(isExpanded: $expanded) {
                        ForEach(defaults, id: \.self) { id in exclusion(id).padding(.vertical, 3) }
                    } label: {
                        Text(L("默认排除", "Default exclusions") + "  ·  " + String(defaults.count))
                    }
                }
                if defaults.count != Preferences.defaultExcluded.count {
                    Button(L("恢复默认排除项", "Restore default exclusions")) { model.prefs.excluded.formUnion(Preferences.defaultExcluded) }
                }
            }
            Section {
                if model.prefs.rules.isEmpty {
                    Text(L("暂无悬浮规则", "No floating rules")).foregroundStyle(.secondary)
                }
                ForEach(model.prefs.rules) { rule in
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            appLabel(rule.bundle)
                            Text(rule.prefix + "…").foregroundStyle(.secondary).lineLimit(1).textSelection(.enabled)
                        }
                        Spacer()
                        Button(L("移除", "Remove")) { model.prefs.rules.removeAll { $0.id == rule.id } }
                    }
                }
            } header: {
                Text(L("始终悬浮的窗口", "Always float these windows"))
                    .spotlight(spotlight == .float).id(TourItem.float)
            } footer: {
                Text(L("选中目标窗口，按住 ⌥ 点按快捷操作栏的悬浮按钮，或使用快捷键。", "Select a window, then Option-click Float on the action bar or use the shortcut.") + "  " + model.hotkeys.label(.alwaysFloat))
            }
            Section(L("已学习的最小尺寸", "Learned minimum sizes")) {
                if model.prefs.learned.isEmpty { Text(L("尚未记录最小尺寸", "No minimum sizes recorded")).foregroundStyle(.secondary) }
                ForEach(model.prefs.learned.keys.sorted(), id: \.self) { id in
                    if let size = model.prefs.learned[id] {
                        HStack {
                            appLabel(id)
                            Spacer()
                            Text(dimension(size.width) + " × " + dimension(size.height)).foregroundStyle(.secondary).monospacedDigit()
                            Button(L("忘记", "Forget")) { model.prefs.learned.removeValue(forKey: id) }
                            Button(L("不再学习", "Never learn")) {
                                var p = model.prefs
                                p.learned.removeValue(forKey: id)
                                p.neverLearn.insert(id)
                                model.prefs = p
                            }
                        }
                    }
                }
                if !model.prefs.learned.isEmpty {
                    Button(L("忘记全部尺寸", "Forget all sizes")) { model.prefs.learned.removeAll() }
                }
            }
            if !model.prefs.neverLearn.isEmpty {
                Section(L("不学习最小尺寸", "Never learn sizes for")) {
                    ForEach(model.prefs.neverLearn.sorted(), id: \.self) { id in
                        HStack {
                            appLabel(id)
                            Spacer()
                            Button(L("恢复学习", "Learn again")) { model.prefs.neverLearn.remove(id) }
                        }
                    }
                }
            }
            RoomAdviceSettings(model:model)
        }
        .formStyle(.grouped)
        .fileImporter(isPresented: $showingPicker, allowedContentTypes: [.applicationBundle], allowsMultipleSelection: true) { result in
            do {
                let urls = try result.get()
                let ids = urls.compactMap { Bundle(url: $0)?.bundleIdentifier }
                error = ids.count == urls.count ? nil : L("部分应用缺少标识符，已跳过。", "Some applications had no bundle identifier and were skipped.")
                model.prefs.excluded.formUnion(ids)
            } catch { self.error = error.localizedDescription }
        }
        .fileDialogDefaultDirectory(URL(fileURLWithPath: "/Applications", isDirectory: true))
    }

    private func dimension(_ value: CGFloat) -> String { value > 0 ? String(Int(value)) : L("不限", "Any") }

    private func exclusion(_ bundle: String) -> some View {
        HStack {
            appLabel(bundle)
            Spacer()
            Button(L("移除", "Remove")) { model.prefs.excluded.remove(bundle) }
        }
    }

    private func appLabel(_ bundle: String) -> some View {
        HStack(spacing: 7) {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 22, height: 22)
            } else {
                Image(systemName: "app").frame(width: 22)
            }
            Text(model.appName(bundle)).lineLimit(1).help(bundle)
        }
    }
}

// MARK: - Local statistics

private struct ActivityPreferences: View {
    @ObservedObject var model: Manager
    @State private var confirmReset = false
    private var popular: [(action: Action, count: Int)] {
        let counts = model.stats
        return Action.allCases.map { ($0, counts[$0.rawValue] ?? 0) }
            .filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }
    }

    var body: some View {
        let placed = model.stats["placed"] ?? 0
        let mouse = model.stats["mouse"] ?? 0
        let keyboard = model.stats["keyboard"] ?? 0
        let featured = popular
        let suggestion = [Action.stackNext, .focus, .primary, .tab, .clean, .cheat].first { action in
            !featured.contains { $0.action == action } && !model.hotkeys.label(action).isEmpty
        }
        Form {
            Section {
                HStack(spacing: 0) {
                    metric(L("已排列窗口", "Windows arranged"), value: String(placed), symbol: "macwindow")
                    Divider()
                    metric(L("预计节省时间", "Estimated time saved"), value: time(placed * 3), symbol: "timer")
                }.padding(.vertical, 8)
                if mouse + keyboard > 0 {
                    VStack(spacing: 8) {
                        HStack {
                            Text(L("键盘", "Keyboard") + "   " + String(keyboard))
                            Spacer()
                            Text(L("鼠标", "Mouse") + "   " + String(mouse))
                        }
                        GeometryReader { geo in
                            Capsule().fill(Color.teal)
                                .overlay(alignment: .leading) {
                                    Rectangle().fill(preferenceAccent)
                                        .frame(width: geo.size.width * CGFloat(keyboard) / CGFloat(max(1, keyboard + mouse)))
                                }.clipShape(Capsule())
                        }.frame(height: 7)
                    }
                }
            } header: {
                Text(L("本周", "This week"))
            } footer: {
                Text(L("按手动排列每个窗口约需 3 秒估算。", "Estimated at 3 seconds to arrange each window by hand."))
            }
            if !featured.isEmpty {
                Section(L("常用操作", "Most used")) {
                    ForEach(Array(featured.prefix(3)), id: \.action) { item in
                        LabeledContent(item.action.hotkeyName, value: String(item.count))
                    }
                }
            }
            if let suggestion {
                Section(L("试试这个快捷键", "Try this shortcut")) {
                    LabeledContent(suggestion.hotkeyName, value: model.hotkeys.label(suggestion))
                }
            }
            Section {
                Toggle(L("记录使用次数", "Count activity"), isOn: $model.prefs.countActivity)
                Button(L("重置统计…", "Reset activity…"), role: .destructive) { confirmReset = true }
            } footer: {
                Text(L("仅在本机保存操作次数。关闭后已有记录会保留。", "Only counts are stored on this Mac. Turning this off keeps existing records."))
            }
        }
        .formStyle(.grouped)
        .confirmationDialog(L("清除全部使用统计？", "Clear all activity counts?"), isPresented: $confirmReset, titleVisibility: .visible) {
            Button(L("重置", "Reset"), role: .destructive) { model.resetStats() }
            Button(L("取消", "Cancel"), role: .cancel) {}
        }
    }

    private func metric(_ label: String, value: String, symbol: String) -> some View {
        VStack(spacing: 5) {
            Label(label, systemImage: symbol).foregroundStyle(.secondary)
            Text(value).font(.system(size: 27, weight: .semibold, design: .rounded)).foregroundStyle(preferenceAccent)
        }.frame(maxWidth: .infinity)
    }

    private func time(_ seconds: Int) -> String {
        if seconds < 60 { return String(seconds) + " " + L("秒", "s") }
        if seconds < 3600 { return String(seconds / 60) + " " + L("分钟", "min") }
        return String(seconds / 3600) + " " + L("小时", "h") + " " + String((seconds % 3600) / 60) + " " + L("分钟", "min")
    }
}
