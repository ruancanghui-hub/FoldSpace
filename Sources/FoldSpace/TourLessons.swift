import SwiftUI

private enum Lesson {
    case tile, swap, primary, drag, focus, stack
    case quick, dim, tab, clean, float, resize, count, activity

    static let basics: [Lesson] = [.tile, .swap, .primary, .drag, .focus, .stack]
    static let tools: [Lesson] = [.quick, .dim, .tab, .clean, .float, .resize, .count, .activity]

    var preview: TourItem {
        switch self {
        case .tile: return .layout
        case .swap, .drag: return .swap
        case .primary: return .primary
        case .focus: return .focus
        case .stack: return .stack
        case .quick: return .quick
        case .dim: return .dim
        case .tab: return .tab
        case .clean: return .clean
        case .float: return .float
        case .resize: return .resize
        case .count: return .count
        case .activity: return .tile
        }
    }

    var title: String {
        switch self {
        case .tile: return L("自动平铺", "Tiling")
        case .drag: return L("拖动操作", "Dragging")
        case .focus: return L("专注模式", "Focus")
        case .stack: return L("堆叠", "Stacks")
        case .quick: return L("快捷操作", "Quick actions")
        case .tab: return L("切换窗口", "Tab View")
        case .float: return L("悬浮", "Float")
        case .resize: return L("调整大小", "Resize")
        case .activity: return L("使用统计", "Activity")
        default: return preview.meta.0
        }
    }

    var symbol: String {
        switch self {
        case .drag: return "cursorarrow.motionlines"
        case .activity: return "chart.bar.fill"
        default: return preview.meta.1
        }
    }

    var action: Action? {
        switch self {
        case .tile: return .toggle
        case .drag, .activity, .quick: return nil
        default: return preview.meta.3
        }
    }

    var mouseHint: String {
        let menu = L("菜单栏", "Menu bar") + " → "
        let bar = L("快捷操作", "Quick actions") + " → "
        switch self {
        case .tile: return L("打开新窗口时自动分屏，关闭时其余窗口补位。", "Open a window to tile it. Close one to fill the gap.")
        case .swap, .drag: return L("按住 ⌘ 拖到另一个窗口", "⌘-drag onto another window")
        case .primary: return bar + L("设为主窗口", "Make primary")
        case .focus: return bar + L("专注", "Focus")
        case .stack: return L("点击窗口上方的橙色标记切换堆叠。", "Click an orange mark above the window to switch within the stack.")
        case .quick: return L("将指针停在窗口上方的短线上，即可打开快捷操作栏。", "Rest the pointer on the grip above a window to open the action bar.")
        case .dim, .clean, .count: return menu + title
        case .tab: return L("按住切换快捷键，再点选窗口。", "Hold the switcher shortcut and click a window.")
        case .float: return bar + title
        case .resize: return L("拖动窗口之间的边缘", "Drag a shared edge")
        case .activity: return L("设置", "Settings") + " → " + title
        }
    }
}

/// Edits live only in this tour until the user explicitly starts tiling.
struct TourLessons: View {
    @ObservedObject var model: Manager
    let start: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var step = 0
    @State private var lesson = Lesson.tile
    @State private var keyboard = true
    @State private var expanded = false
    @State private var draft: Preferences
    @State private var showExtra = false

    init(model: Manager, start: @escaping () -> Void) {
        self.model = model
        self.start = start
        _draft = State(initialValue: model.prefs)
    }

    private var titles: [String] {
        [L("常用操作", "Most used"), L("进阶工具", "Power tools"),
         L("默认布局", "Default layout"), L("开启自动平铺", "Start tiling")]
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(nsImage: appIcon(model.prefs.icon)).resizable().frame(width: 32, height: 32)
                Text(titles[step]).font(.title2.bold())
                Spacer()
                if step < 2 {
                    Picker("", selection: $keyboard) {
                        Text(L("键盘", "Keyboard")).tag(true)
                        Text(L("鼠标", "Mouse")).tag(false)
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 170)
                }
                Button { dismiss() } label: {
                    Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(.secondary)
                }.buttonStyle(.plain).accessibilityLabel(L("关闭", "Close"))
            }.frame(height: 68)
            Divider()
            Group {
                switch step {
                case 0, 1: lessons
                case 2: customize
                default: ready
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            HStack(spacing: 8) {
                Button(step == 0 ? L("关闭", "Close") : L("上一步", "Back")) {
                    if step == 0 { dismiss() } else { move(to: step - 1) }
                }.buttonStyle(.plain)
                Spacer()
                ForEach(titles.indices, id: \.self) { index in
                    Button { move(to: index) } label: {
                        Capsule().fill(index == step ? foldTint : Color.secondary.opacity(0.35))
                            .frame(width: index == step ? 22 : 8, height: 7)
                            .frame(height: 24).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel(titles[index])
                        .accessibilityAddTraits(index == step ? .isSelected : [])
                }
                Spacer()
                Button {
                    if step < 3 { move(to: step + 1) } else { finish() }
                } label: {
                    Text(step == 3 ? L("开启自动平铺", "Start tiling") : L("继续", "Continue"))
                        .fontWeight(.semibold).padding(.horizontal, 8)
                }.buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction)
                    .disabled(step == 3 && (model.checkingWindows || model.resettingAccess))
            }.frame(height: 66)
        }
        .padding(.horizontal, 24).frame(width: 620, height: 500)
        .background(LinearGradient(colors: [Color(red:0.14, green:0.15, blue:0.23), Color(red:0.085, green:0.09, blue:0.13)], startPoint:.topLeading, endPoint:.bottomTrailing))
        .tint(foldTint).preferredColorScheme(.dark)
        .onExitCommand { if expanded { expanded = false } else { dismiss() } }
    }

    private func move(to index: Int) {
        expanded = false
        showExtra = false
        lesson = index == 1 ? .quick : .tile
        step = index
    }

    private func finish() {
        var updated = model.prefs
        updated.layout = draft.layout
        updated.count = draft.count
        updated.style = draft.style
        updated.overflowFloat = draft.overflowFloat
        model.prefs = updated
        dismiss()
        DispatchQueue.main.async(execute: start)
    }

    private var lessons: some View {
        VStack(spacing: 14) {
            if expanded {
                demonstration.frame(width: 390, height: 214)
                HStack {
                    instruction
                    Spacer()
                    Button(L("返回", "Back")) { expanded = false }
                }
            } else {
                HStack(spacing: 20) {
                    demonstration.frame(width: 245, height: 137)
                    instruction.frame(maxWidth: .infinity, alignment: .leading)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: step == 0 ? 3 : 4), spacing: 8) {
                    ForEach(step == 0 ? Lesson.basics : Lesson.tools, id: \.self) { card in
                        Button {
                            lesson = card
                            expanded = true
                        } label: {
                            VStack(spacing: 5) {
                                Image(systemName: card.symbol).font(.system(size: 17, weight: .medium))
                                Text(card.title).font(.callout).lineLimit(2).minimumScaleFactor(0.82)
                            }
                            .frame(maxWidth: .infinity).frame(height: 69)
                            .background(lesson == card ? foldTint.opacity(0.44) : .white.opacity(0.065),
                                        in: RoundedRectangle(cornerRadius: 11))
                            .overlay(RoundedRectangle(cornerRadius: 11).stroke(lesson == card ? foldTint : .clear))
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        .onHover { inside in if inside { lesson = card } }
                        .accessibilityAddTraits(lesson == card ? .isSelected : [])
                    }
                }
            }
        }
    }

    private var instruction: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(lesson.title).font(.title3.bold())
            if keyboard, let action = lesson.action {
                let shortcut = model.hotkeys.label(action)
                if !model.hotkeys.enabled || shortcut.isEmpty {
                    Text(L("设置", "Settings") + " → " + L("键盘", "Keyboard"))
                        .foregroundStyle(.secondary)
                } else {
                    Text(shortcut).font(.system(size: 17, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 11).padding(.vertical, 6).background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 7))
                }
                Text(action.hotkeyName).font(.callout).foregroundStyle(.secondary)
            } else {
                Text(lesson.mouseHint).font(.body).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder private var demonstration: some View {
        if lesson == .activity {
            VStack(spacing: 8) {
                Image(systemName: "chart.bar.fill").font(.largeTitle).foregroundStyle(.mint)
                Text(String(model.stats["placed"] ?? 0)).font(.system(size: 30, weight: .bold, design: .rounded))
                Text(L("本周", "This week") + " · " + L("已排列窗口", "Windows arranged")).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, maxHeight: .infinity).background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        } else {
            AnimatedWindowSketch(item: lesson.preview)
                .overlay {
                    if !keyboard || lesson.action == nil { LessonPointer(lesson: lesson) }
                }.id(lesson).id(keyboard)
        }
    }

    private var customize: some View {
        VStack(spacing: 16) {
            HStack(spacing: 24) {
                TourLayoutPreview(prefs: draft, extra: showExtra).frame(width: 255, height: 145)
                VStack(alignment: .leading, spacing: 9) {
                    Text(L("默认布局", "Default layout")).font(.headline)
                    Picker("", selection: $draft.layout) {
                        ForEach(Layout.allCases, id: \.self) { layout in Text(layout.name).tag(layout) }
                    }.labelsHidden().pickerStyle(.segmented)
                    Text(L("窗口上限", "Window limit")).font(.headline)
                    Picker("", selection: $draft.count) {
                        ForEach(1...4, id: \.self) { n in Text(String(n)).tag(n) }
                    }.labelsHidden().pickerStyle(.segmented)
                }
            }
            VStack(spacing: 12) {
                Picker(L("高亮方式", "Highlight"), selection: $draft.style) {
                    Text(L("无", "None")).tag(0)
                    Text(L("当前窗口边框", "Active border")).tag(1)
                    Text(L("所有窗口边框", "All borders")).tag(2)
                    Text(L("当前窗口柔光", "Active glow")).tag(3)
                }.pickerStyle(.segmented)
                HStack {
                    Picker(L("当前屏幕已满", "When the screen is full"), selection: $draft.overflowFloat) {
                        Text(L("堆叠在当前窗口上", "Stack in the active tile")).tag(false)
                        Text(L("居中悬浮", "Float in the middle")).tag(true)
                    }.onChange(of: draft.overflowFloat) { _, _ in showExtra = true }
                    Button(showExtra ? L("还原", "Put back") : L("再开一个窗口", "Add a window")) { showExtra.toggle() }
                }
            }.padding(16).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private var ready: some View {
        VStack(spacing: 12) {
            TourLayoutPreview(prefs: draft, extra: false).frame(width: 308, height: 162)
            Text(draft.layout.name + " · " + L("窗口上限", "Window limit") + " " + String(draft.count)).font(.headline)
            Text(model.stage ? L("请在控制中心关闭台前调度，平铺将自动恢复。","Turn off Stage Manager in Control Center to resume tiling.")
                : model.trusted ? L("点击开启后，当前桌面的窗口会自动排列。","Start tiling to arrange the current desktop.")
                : L("授权后才能移动其他应用的窗口。","Allow Accessibility to move windows."))
                .foregroundStyle(.secondary).multilineTextAlignment(.center)
            if let warning = model.hotkeys.warning {
                Text(warning).foregroundStyle(.orange).font(.caption).lineLimit(2)
            }
        }
    }
}

private struct LessonPointer: View {
    let lesson: Lesson
    @State private var moved = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var point: UnitPoint {
        switch lesson {
        case .swap, .drag: return UnitPoint(x: 0.78, y: 0.24)
        case .resize: return UnitPoint(x: 0.65, y: 0.52)
        case .tab: return UnitPoint(x: 0.51, y: 0.48)
        case .tile, .dim, .count, .clean: return UnitPoint(x: 0.89, y: 0.11)
        default: return UnitPoint(x: 0.28, y: 0.12)
        }
    }

    var body: some View {
        GeometryReader { geo in
            let start = lesson == .resize ? UnitPoint(x: 0.54, y: 0.52) : UnitPoint(x: 0.24, y: 0.26)
            let position = moved || reduceMotion ? point : start
            Image(systemName: lesson == .resize ? "arrow.left.and.right" : "cursorarrow")
                .font(.system(size: 15, weight: .bold)).foregroundStyle(.black)
                .padding(5).background(.white.opacity(0.94), in: Circle())
                .shadow(color: .black.opacity(0.42), radius: 4, y: 1)
                .position(x: position.x * geo.size.width, y: position.y * geo.size.height)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task {
            guard !reduceMotion else { return }
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.44)) { moved = true }
        }
    }
}

private struct TourLayoutPreview: View {
    let prefs: Preferences
    let extra: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let geometry = Geometry(area: area, layout: prefs.layout, gap: 38, ratio: prefs.ratio)
        let frames = geometry.frames(count: min(geometry.capacity, prefs.count))
        ZStack {
            LinearGradient(colors: [.blue, .indigo, .purple], startPoint: .topLeading, endPoint: .bottomTrailing)
            GeometryReader { proxy in
                ForEach(frames.indices, id: \.self) { i in
                    let rect = frames[i]
                    let sx = proxy.size.width / area.width
                    let sy = proxy.size.height / area.height
                    window(index: i, active: i == 0, stacked: extra && !prefs.overflowFloat && i == 0)
                        .frame(width: rect.width * sx, height: rect.height * sy)
                        .position(x: rect.midX * sx, y: rect.midY * sy)
                }
            }
            if extra && prefs.overflowFloat {
                window(index: 4, active: false, stacked: false).frame(width: 142, height: 89)
                    .shadow(color: .black.opacity(0.42), radius: 12, y: 5)
            }
        }.clipShape(RoundedRectangle(cornerRadius: 11))
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.32), value: frames)
    }

    private func window(index: Int, active: Bool, stacked: Bool) -> some View {
        let accent = Color(nsColor: prefs.color)
        let border = prefs.style == 2 || (active && prefs.style == 1)
        return RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.96))
            .overlay(Image(systemName: ["safari.fill","calendar","message.fill","photo.fill","doc.text.fill"][stacked ? 4 : index])
                .font(.title3).foregroundStyle(.indigo))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(border ? accent : .clear, lineWidth: 2.5))
            .overlay(alignment: .top) {
                if stacked {
                    HStack(spacing: 3) {
                        Capsule().fill(.orange).frame(width: 16, height: 4)
                        Capsule().fill(.orange.opacity(0.65)).frame(width: 8, height: 4)
                    }.offset(y: -3)
                } else if active && prefs.style == 3 {
                    Capsule().fill(accent).frame(height: 4).shadow(color: accent, radius: 4).shadow(color: accent, radius: 6)
                }
            }
    }
}
