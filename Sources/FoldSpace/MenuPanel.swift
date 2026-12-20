import SwiftUI
import AppKit

struct MenuPanel: View {
    @ObservedObject var model: Manager
    @ObservedObject var hotkeys: Hotkeys
    let height: CGFloat
    @State private var listing = false
    private var status: String {
        if model.checkingWindows { return L("正在验证分屏","Testing tiling") }
        if !model.trusted { return L("需要辅助功能权限","Accessibility required") }
        if !model.ready { return L("等待完成设置","Finish setup") }
        if model.stage { return L("台前调度期间已暂停","Paused for Stage Manager") }
        if !model.prefs.enabled { return L("已暂停","Tiling paused") }
        let n = model.screens.reduce(0) { $0 + model.board($1).stacks.reduce(0) { $0 + $1.ids.count } }
        return (model.focused.isEmpty ? L("自动平铺","Tiling") : L("专注模式","Focus")) + " · " + String(n) + L(" 个窗口"," windows")
    }
    private func row(_ symbol:String,_ label:String,_ hint:String = "",action:@escaping ()->Void) -> some View {
        Button(action:action) {
            HStack(spacing:10) {
                Image(systemName:symbol).frame(width:18).foregroundStyle(.secondary)
                Text(label).lineLimit(1)
                Spacer()
                Text(hint).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                Image(systemName:"chevron.right").font(.caption2).foregroundStyle(.tertiary)
            }.frame(height:24).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    private func toggle(_ symbol:String,_ label:String,_ binding:Binding<Bool>,_ hint:String = "") -> some View {
        Toggle(isOn:binding) {
            HStack(spacing:10) {
                Image(systemName:symbol).frame(width:18).foregroundStyle(.secondary)
                Text(label).lineLimit(1)
                Spacer()
                Text(hint).foregroundStyle(.tertiary).font(.callout)
            }
        }.toggleStyle(.switch).controlSize(.small).frame(height:25)
    }
    @ViewBuilder private func layouts(_ d:Display) -> some View {
        let p = d.plan(model.prefs)
        let capacity = d.geometry(model.prefs).capacity
        VStack(spacing:10) {
            HStack {
                if model.screens.count > 1 {
                    Picker("",selection:Binding(get:{d.key},set:{model.selected = $0})) {
                        ForEach(model.screens) { Text($0.name).tag($0.key) }
                    }.labelsHidden().fixedSize()
                } else {
                    Label(d.name,systemImage:"display").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                if p.splits != Splits() {
                    Button(L("重置尺寸","Reset sizes")) { model.perform(.reset) }.font(.caption)
                }
            }
            DesktopPreview(model:model,screen:d).frame(height:110)
            if model.running && !model.checkingWindows && model.screens.count == 1 {
                HStack {
                    Text(L("已识别","Found") + " \(model.report.matched)")
                    Spacer()
                    Text(L("可调整","Resizable") + " \(model.report.eligible)")
                    Spacer()
                    Text(L("已就位","In place") + " \(model.report.aligned + model.report.placed)")
                }.font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
            HStack(spacing:6) {
                Button { model.splitNow(d,stackedVertically:false) } label: {
                    Label(L("左右分屏","Side by side"),systemImage:"rectangle.split.2x1")
                        .frame(maxWidth:.infinity).lineLimit(1).minimumScaleFactor(0.8)
                }.disabled(d.portrait)
                Button { model.splitNow(d,stackedVertically:true) } label: {
                    Label(L("上下分屏","Top and bottom"),systemImage:"rectangle.split.1x2")
                        .frame(maxWidth:.infinity).lineLimit(1).minimumScaleFactor(0.8)
                }
            }.buttonStyle(.borderedProminent).controlSize(.regular)
                .help(L("排列当前屏幕最前面的两个可调整窗口","Split the front two resizable windows on this display"))
            HStack(spacing:5) {
                ForEach(Layout.allCases,id:\.self) { layout in
                    Button {
                        model.applyLayout(d,layout:layout)
                    } label: {
                        VStack(spacing:4) {
                            LayoutGlyph(layout:layout,portrait:d.portrait)
                            Text(layout.name).font(.caption).lineLimit(1).minimumScaleFactor(0.7)
                        }.frame(maxWidth:.infinity,minHeight:47)
                            .foregroundStyle(p.layout == layout ? Color.white : .primary)
                            .background(p.layout == layout ? foldTint : Color.primary.opacity(0.055),in:RoundedRectangle(cornerRadius:8))
                    }.disabled(d.portrait && layout == .columns).buttonStyle(.plain).help(layout.name)
                }
            }
            HStack(spacing:5) {
                Text(L("窗口上限","Window limit")).foregroundStyle(.secondary)
                Spacer()
                ForEach(1...max(4,capacity),id:\.self) { n in
                    Button {
                        model.applyLayout(d,count:n)
                    } label: {
                        Text(String(n)).fontWeight(.medium).frame(width:29,height:23)
                            .background(d.limit(model.prefs) == n ? foldTint.opacity(0.18) : .clear,in:RoundedRectangle(cornerRadius:6))
                            .foregroundStyle(n > capacity ? Color.secondary.opacity(0.4) : (d.limit(model.prefs) == n ? foldTint : Color.primary))
                    }.buttonStyle(.plain).disabled(n > capacity)
                }
            }
            if capacity < 4 {
                Text(L("当前屏幕与布局可容纳的窗口数","This layout fits up to") + " · " + String(capacity))
                    .font(.caption).foregroundStyle(.secondary).frame(maxWidth:.infinity,alignment:.leading)
            }
        }
    }
    @ViewBuilder private var actions: some View {
        if let d = model.display { layouts(d) }
        Divider()
        row("rectangle.3.group",L("工作场景","Setups"),model.prefs.setups.first(where:{ $0.id == model.lastSetup })?.name ?? "") { listing = true }
            .overlay(alignment:.leading) {
                if model.suggestSavingSetup { Circle().fill(Color.accentColor).frame(width:6,height:6).offset(x:-7,y:-6).allowsHitTesting(false) }
            }
        row("arrow.triangle.2.circlepath",L("重新平铺","Retile"),hotkeys.label(.retile)) { model.perform(.retile) }
        toggle("rectangle.inset.filled",L("窗口描边","Borders"),Binding(get:{model.prefs.style != 0},set:{ model.prefs.style = $0 ? 1 : 0 }))
        toggle("cursorarrow.motionlines",L("悬停激活","Hover focus"),$model.prefs.hover)
        Divider()
        toggle("scope",L("专注模式","Focus"),Binding(get:{ model.display.map { model.focused[$0.context] != nil } ?? false },set:{ _ in model.perform(.focus) }),hotkeys.label(.focus))
        toggle("eye.slash",L("防窥模式","No peek"),Binding(get:{ model.dim },set:{ _ in model.perform(.dim) }),hotkeys.label(.dim))
        if model.dim {
            HStack {
                Slider(value:$model.prefs.dimAmount,in:0.1...0.9,step:0.05)
                Text(Double(model.prefs.dimAmount).formatted(.percent)).monospacedDigit()
            }
        }
        toggle("rectangle.dashed",L("纯净空间","Clean Space"),Binding(get:{model.isClean},set:{ _ in model.perform(.clean) }),hotkeys.label(.clean))
        if let w = model.active {
            Divider()
            toggle("app",L("平铺 ","Tile ") + w.app,Binding(get:{ !model.prefs.excluded.contains(w.bundle) },set:{
                if $0 { model.prefs.excluded.remove(w.bundle) } else { model.prefs.excluded.insert(w.bundle) }
            }))
        }
        Divider()
        row("keyboard",L("快捷键","Keyboard shortcuts"),hotkeys.enabled ? (hotkeys.warning == nil ? "" : "⚠") : L("已关闭","Off")) { model.showSettings(.keyboard) }
    }
    @ViewBuilder private var setups: some View {
        row("chevron.left",L("返回","Back")) { listing = false }
        Text(L("工作场景","Setups")).font(.title2.bold()).frame(maxWidth:.infinity,alignment:.leading)
        Text(L("打开场景会隐藏其他应用，不会退出它们。","Other apps will be hidden, never quit.")).foregroundStyle(.secondary)
        ForEach(model.prefs.setups) { saved in
            row(model.lastSetup == saved.id ? (model.unchanged(saved) ? "checkmark.circle.fill" : "circle.dashed") : "square.grid.2x2",saved.name,hotkeys.setupLabel(saved.id)) { model.openSetup(saved.id) }
                .disabled(!model.running)
        }
        Divider()
        row("plus.circle",L("保存或管理布局","Save or manage setups")) { model.showSettings(.setups) }
    }
    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:9) {
                Image(nsImage:appIcon(model.prefs.icon)).resizable().frame(width:36,height:36)
                VStack(alignment:.leading,spacing:3) {
                    Text("FoldSpace").font(.system(size:16,weight:.semibold,design:.rounded))
                    HStack(spacing:5) {
                        Circle().fill(model.running ? Color.green : (!model.trusted ? Color.red : model.ready && !model.prefs.enabled ? Color.gray : Color.orange)).frame(width:6,height:6)
                        Text(status).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Toggle("",isOn:Binding(get:{model.tilingEnabled},set:{ model.setTilingEnabled($0) })).labelsHidden().toggleStyle(.switch)
            }.padding(.horizontal,15).padding(.vertical,12)
            Divider()
            ScrollView {
                VStack(alignment:.leading,spacing:7) {
                    if let hint = model.statusHint {
                        VStack(alignment:.leading,spacing:8) {
                            Text(hint).font(.callout).fixedSize(horizontal:false,vertical:true)
                            if !model.trusted {
                                Button(L("检查辅助功能权限","Check Accessibility")) { model.presentAccess() }
                                    .buttonStyle(.borderedProminent)
                            } else if !model.ready && !model.checkingWindows {
                                Button(L("开启自动平铺","Start tiling")) { model.setTilingEnabled(true) }
                                    .buttonStyle(.borderedProminent)
                            }
                        }.frame(maxWidth:.infinity,alignment:.leading).padding(10)
                            .background(foldTint.opacity(0.085),in:RoundedRectangle(cornerRadius:10))
                    }
                    if let warning = hotkeys.warning {
                        Text(warning).font(.caption).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)
                    }
                    if listing { setups } else { actions }
                }.padding(.horizontal,18).padding(.vertical,12).disabled(model.checkingWindows)
            }
            Divider()
            HStack {
                Button { model.showSettings(.overview) } label: { Label(L("设置","Settings"),systemImage:"gearshape") }
                Spacer()
                Button { model.runWindowCheck() } label: { Label(L("验证分屏","Test tiling"),systemImage:"checkmark.rectangle") }
                    .disabled(model.checkingWindows)
                Spacer()
                Button { NSApp.terminate(nil) } label: { Label(L("退出","Quit"),systemImage:"power") }
            }.buttonStyle(.plain).foregroundStyle(.secondary).padding(.horizontal,18).padding(.vertical,13)
        }.frame(width:336,height:height).tint(foldTint)
    }
}
