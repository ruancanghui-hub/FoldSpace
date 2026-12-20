import AppKit
import SwiftUI

let foldTint = Color(red:0.38,green:0.37,blue:0.95)

struct LayoutGlyph: View {
    let layout: Layout
    var portrait = false
    var body: some View {
        let size = portrait ? CGSize(width:1280,height:2000) : CGSize(width:2000,height:1280)
        let g = Geometry(area:CGRect(origin:.zero,size:size),layout:layout,gap:0)
        let frames = g.frames(count:layout == .columns || layout == .rows ? 3 : 4)
        Canvas { ctx,sz in
            for r in frames {
                let rect = CGRect(x:r.minX*sz.width/size.width,y:r.minY*sz.height/size.height,
                                  width:r.width*sz.width/size.width,height:r.height*sz.height)
                ctx.fill(Path(roundedRect:rect.insetBy(dx:1.15,dy:1.15),cornerRadius:1.2),with:.foreground)
            }
        }.frame(width:24,height:17)
    }
}

struct DesktopPreview: View {
    @ObservedObject var model: Manager
    var screen: Display?
    var sample = false
    var large = false
    var count: Int? = nil
    var layout: Layout? = nil
    private func icon(_ w: LiveWindow?, _ i:Int) -> NSImage? {
        if let w,let img = NSRunningApplication(processIdentifier:w.pid)?.icon { return img }
        let apps = ["com.apple.Safari","com.apple.Notes","com.apple.finder","com.apple.Music","com.apple.iCal"]
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier:apps[i % apps.count]) {
            return NSWorkspace.shared.icon(forFile:url.path)
        }
        return nil
    }
    var body: some View {
        let d = screen ?? Display(key:"demo",name:"",area:CGRect(x:0,y:0,width:1550,height:940),
                                   bounds:CGRect(x:0,y:0,width:1550,height:940),space:0)
        let board = model.board(d)
        let demo = sample || !model.running
        let g = Geometry(area:CGRect(origin:.zero,size:d.area.size),layout:layout ?? d.plan(model.prefs).layout ?? .grid,
                         gap:large ? 22 : 16,ratio:model.prefs.ratio,splits:sample ? Splits() : d.plan(model.prefs).splits,
                         displaySize:d.bounds.size)
        let mock = g.frames(count:min(g.capacity,count ?? d.limit(model.prefs)))
        let real = (model.frames[d.context] ?? []).map { $0.offsetBy(dx:-d.area.minX,dy:-d.area.minY) }
        let frames = demo ? mock : real
        GeometryReader { proxy in
            let sx = proxy.size.width / max(1,d.area.width)
            let sy = proxy.size.height / max(1,d.area.height)
            ZStack(alignment:.topLeading) {
                LinearGradient(colors:[Color(red:0.16,green:0.25,blue:0.66),Color(red:0.39,green:0.42,blue:0.95),Color(red:0.95,green:0.66,blue:0.66)],startPoint:.topLeading,endPoint:.bottomTrailing)
                if !sample && !model.running {
                    Text(L("布局预览","Layout preview")).font(.caption2.bold()).foregroundStyle(.white)
                        .padding(.horizontal,7).padding(.vertical,3).background(.black.opacity(0.65),in:Capsule())
                        .padding(7).zIndex(1)
                } else if !sample && (frames.isEmpty || frames.allSatisfy({ $0.isNull })) {
                    Text(L("没有可平铺的窗口","No windows to tile")).font(.callout.weight(.medium)).foregroundStyle(.white)
                        .frame(maxWidth:.infinity,maxHeight:.infinity)
                }
                ForEach(frames.indices,id:\.self) { i in
                    let f = frames[i]
                    if !f.isNull {
                        let st = !demo && board.stacks.indices.contains(i) ? board.stacks[i] : nil
                        let key = st?.front
                        let active = demo ? i == 0 : key == model.current
                        let focused = !demo && key != nil && model.focused[d.context] == key
                        let w = key.flatMap { model.windows[$0] }
                        let size = max(6,min(f.width*sx*0.55,f.height*sy*0.6,large ? 58 : 34))
                        ZStack {
                            let shape = RoundedRectangle(cornerRadius:large ? 10 : 5,style:.continuous)
                            shape.fill(.white.opacity(active ? 0.94 : 0.72))
                                .overlay(shape.strokeBorder(.white.opacity(active ? 1 : 0.35),lineWidth:active ? 2 : 1))
                                .shadow(color:.black.opacity(0.15),radius:6,y:4)
                            if large && f.width*sx>60 && f.height*sy>52 {
                                VStack {
                                    HStack(spacing:4) {
                                        ForEach([Color.red,.orange,.green],id:\.self) { c in Circle().fill(c.opacity(0.8)).frame(width:6,height:6) }
                                        Spacer()
                                    }.padding(10)
                                    Spacer()
                                }
                            }
                            if let image = icon(w,i) {
                                Image(nsImage:image).resizable().interpolation(.high).frame(width:size,height:size)
                            } else {
                                let icons = ["safari.fill","note.text","folder.fill","music.note","calendar"]
                                let shades: [Color] = [.blue,.orange,.indigo,.pink,.red]
                                Image(systemName:icons[i%icons.count]).resizable().scaledToFit()
                                    .frame(width:size*0.6,height:size*0.6).foregroundStyle(.white)
                                    .frame(width:size*0.9,height:size*0.9)
                                    .background(shades[i%shades.count].gradient,in:RoundedRectangle(cornerRadius:size*0.22))
                                    .shadow(color:.black.opacity(0.14),radius:2,y:2)
                            }
                            if focused {
                                Text(L("专注模式","Focus")).font(.caption2.bold()).foregroundStyle(.white)
                                    .padding(.horizontal,6).padding(.vertical,2).background(foldTint,in:Capsule())
                                    .offset(y:-max(0,f.height*sy/2-12))
                            }
                            if let st, st.ids.count>1 {
                                Text(String(st.ids.count)).font(.system(size:9,weight:.bold)).foregroundStyle(.white)
                                    .padding(3).background(.orange,in:Circle()).offset(x:size*0.4,y:size*0.4)
                            }
                        }.frame(width:max(1,f.width*sx-3),height:max(1,f.height*sy-3))
                            .opacity(!demo && model.focused[d.context] != nil && !active ? 0.32 : 1)
                            .position(x:f.midX*sx,y:f.midY*sy)
                            .onTapGesture { if let key { model.closeMenu(); model.activate(key) } }
                            .help(w?.app ?? "")
                    }
                }
            }.animation(.spring(duration:0.38,bounce:0.14),value:frames)
        }.clipShape(RoundedRectangle(cornerRadius:large ? 18 : 10,style:.continuous))
    }
}

struct WelcomeView: View {
    @ObservedObject var model:Manager
    var close:()->Void
    @State private var step: Int
    @State private var lessons = false
    init(model:Manager, startAtAccess:Bool = false, close:@escaping ()->Void) {
        self.model = model
        self.close = close
        _step = State(initialValue:startAtAccess ? 1 : 0)
    }
    private var primaryLabel: String {
        if step == 0 { return L("继续","Continue") }
        if model.trusted { return model.stage ? L("完成","Done") : L("开启自动平铺","Start tiling") }
        if model.pendingPermission || model.permissionFeedback != .none { return L("重新检查","Check again") }
        return L("申请辅助功能权限","Request access")
    }
    @State private var layout = Layout.grid
    @State private var count = 3
    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:8) {
                Image(nsImage:appIcon(model.prefs.icon)).resizable().frame(width:34,height:34)
                Text("FoldSpace").font(.system(size:18,weight:.semibold,design:.rounded))
                Spacer()
                Picker("",selection:$model.prefs.language) {
                    Text(L("跟随系统","System")).tag("system")
                    Text("简体中文").tag("zh-Hans")
                    Text("English").tag("en")
                    Text("Español").tag("es")
                    Text("日本語").tag("ja")
                    Text("한국어").tag("ko")
                }.labelsHidden().fixedSize()
            }.padding(.horizontal,28).padding(.top,28)
            Spacer()
            if step == 0 {
                DesktopPreview(model:model,sample:true,large:true,count:count,layout:layout)
                    .frame(width:416,height:207).shadow(color:foldTint.opacity(0.26),radius:28,y:12)
                HStack(spacing:6) {
                    ForEach(Layout.allCases,id:\.self) { item in
                        Button { layout = item } label: {
                            LayoutGlyph(layout:item).frame(width:40,height:28)
                                .background(item == layout ? foldTint : .clear,in:RoundedRectangle(cornerRadius:7))
                        }.buttonStyle(.plain).help(item.name)
                    }
                    Divider().frame(height:17).padding(.horizontal,4)
                    ForEach(1...4,id:\.self) { n in
                        Button { count = n } label: {
                            Text(String(n)).bold().frame(width:28,height:28)
                                .background(count == n ? Color.white.opacity(0.16) : .clear,in:RoundedRectangle(cornerRadius:7))
                        }.buttonStyle(.plain)
                    }
                }.padding(5).background(.white.opacity(0.06),in:RoundedRectangle(cornerRadius:11)).padding(.top,15)
                Text(L("让窗口自动排好","Windows that arrange themselves")).font(.system(size:26,weight:.bold)).padding(.top,23)
                Text(L("选一个起始布局。打开新窗口时自动分屏，关闭时其余窗口补位。","Pick a starting layout. Windows tile as they open and fill the gaps as they close."))
                    .foregroundStyle(.secondary).padding(.top,7)
            } else {
                PermissionPane(model:model)
            }
            Spacer()
            HStack {
                Button(step == 0 ? L("稍后设置","Set up later") : L("上一步","Back")) {
                    if step == 0 { close() } else { step = 0 }
                }.buttonStyle(.plain).foregroundStyle(.secondary)
                Button(L("功能演示","Feature tour")) {
                    if step == 0 {
                        model.prefs.layout = layout
                        model.prefs.count = count
                    }
                    lessons = true
                }.buttonStyle(.plain).foregroundStyle(.secondary).padding(.leading,14)
                Spacer()
                Button {
                    if step == 0 {
                        model.prefs.layout = layout
                        model.prefs.count = count
                        model.recheckTrust()
                        step = 1
                    } else if model.trusted {
                        if model.finishWelcome() { close() }
                    } else if model.pendingPermission || model.permissionFeedback != .none {
                        model.recheckTrust(report:true)
                        model.refresh()
                    } else { model.requestAccess() }
                } label: {
                    Text(primaryLabel)
                        .fontWeight(.semibold).padding(.horizontal,12).padding(.vertical,4)
                }.buttonStyle(.borderedProminent).tint(foldTint).controlSize(.large).keyboardShortcut(.defaultAction).disabled(model.resettingAccess || model.checkingWindows)
            }.padding(.horizontal,32).padding(.bottom,26)
        }.frame(width:608,height:524)
        .background(LinearGradient(colors:[Color(red:0.135,green:0.14,blue:0.22),Color(red:0.09,green:0.095,blue:0.13)],startPoint:.top,endPoint:.bottom))
        .preferredColorScheme(.dark)
        .onAppear { layout = model.prefs.layout; count = model.prefs.count }
        .sheet(isPresented:$lessons) {
            TourLessons(model:model) {
                layout = model.prefs.layout
                count = model.prefs.count
                step = 1
                if model.recheckTrust(), model.finishWelcome() { close() }
            }.frame(width:620,height:500).preferredColorScheme(.dark)
        }
    }
}

struct PermissionPane: View {
    @ObservedObject var model: Manager

    @ViewBuilder var hint: some View {
        switch model.permissionFeedback {
        case .none, .waiting:
            Text(L("如果开关已打开，请先重新检查。仍未识别时，移除旧条目，再用「＋」添加下方应用。","If the switch is on, check again. If needed, remove the old entry and use + to add the app below."))
                .foregroundStyle(.secondary)
        case .notRecognized:
            Text(L("系统仍未授权当前副本。可重启检测，或重置后重新授权。","macOS has not authorized this copy. Restart to check, or reset and allow it again."))
                .foregroundStyle(.orange)
        case .resetFailed:
            Text(L("重置失败。请在辅助功能列表中用「−」移除 FoldSpace，再用「＋」添加下方应用。","Reset failed. Remove FoldSpace with − in Accessibility, then add the app below with +."))
                .foregroundStyle(.orange)
        case .restartFailed:
            Text(L("请从菜单栏退出 FoldSpace，再从下方位置打开。","Quit FoldSpace from the menu bar and reopen it from the location below."))
                .foregroundStyle(.orange)
        }
    }

    var body: some View {
        VStack(spacing:14) {
            if model.trusted {
                Image(systemName:"checkmark.circle.fill")
                    .font(.system(size:69,weight:.medium)).foregroundStyle(.mint)
                    .frame(width:112,height:112).background(Color.mint.opacity(0.09),in:RoundedRectangle(cornerRadius:28))
                Text(L("已获得辅助功能权限","Accessibility is enabled"))
                    .font(.system(size:25,weight:.bold))
                if !model.stage {
                    Button(L("验证分屏","Test tiling")) { model.runWindowCheck() }
                        .disabled(model.checkingWindows)
                }
                Text(model.stage
                     ? L("台前调度已开启，关闭后将自动恢复平铺。","Stage Manager is on. Tiling resumes when you turn it off.")
                     : L("FoldSpace 已可调整窗口。点击下方按钮开始，按 ⌃⌥T 可暂停。","FoldSpace can now arrange windows. Start below and use ⌃⌥T to pause."))
                    .foregroundStyle(.secondary).multilineTextAlignment(.center)
            } else {
                Image(systemName:"accessibility").font(.system(size:46,weight:.medium)).foregroundStyle(.indigo)
                Text(L("允许移动和调整窗口","Allow window management")).font(.system(size:24,weight:.bold))
                Text(L("在「系统设置 → 隐私与安全性 → 辅助功能」中开启 FoldSpace。","Enable FoldSpace in System Settings → Privacy & Security → Accessibility."))
                    .multilineTextAlignment(.center)
                hint.font(.callout).multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
                HStack(spacing:9) {
                    Image(nsImage:appIcon(model.prefs.icon)).resizable().frame(width:32,height:32)
                    VStack(alignment:.leading,spacing:3) {
                        Text(L("当前运行的应用","Running copy")).font(.caption).foregroundStyle(.secondary)
                        Text(model.accessPath).font(.system(size:12,design:.monospaced))
                            .textSelection(.enabled).lineLimit(1).truncationMode(.middle).help(model.accessPath)
                    }
                    Spacer(minLength:8)
                    Button(L("在访达中显示","Show in Finder")) { model.revealApp() }
                }.padding(12).background(.white.opacity(0.07),in:RoundedRectangle(cornerRadius:12))
                HStack(spacing:12) {
                    Button(L("打开系统设置","Open System Settings")) { model.openAccessSettings() }
                    Button(L("重启检测","Restart and check")) { model.reopenApp() }
                    Button(L("重置授权…","Reset access…")) { model.resetAccessAfterConfirmation() }
                }.disabled(model.resettingAccess || model.checkingWindows)
                if model.resettingAccess { ProgressView().controlSize(.small) }
            }
        }.frame(width:510)
    }
}
