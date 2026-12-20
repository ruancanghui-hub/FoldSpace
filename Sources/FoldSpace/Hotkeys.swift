import SwiftUI
import Carbon.HIToolbox
import ApplicationServices

enum Action: String, CaseIterable {
    case toggle, cheat, left, right, up, down, primary, next, previous, stackNext, stackPrevious
    case tab, tabBack, grow, shrink, reset, grid, columns, rows, side
    case count1, count2, count3, count4, count5, float, alwaysFloat, focus, dim, clean, retile

    var hotkeyName: String {
        switch self {
        case .toggle: return L("开启或暂停平铺", "Toggle automatic tiling")
        case .cheat: return L("快捷键速查表", "Shortcut guide")
        case .left: return L("向左交换或跨屏", "Swap or move left")
        case .right: return L("向右交换或跨屏", "Swap or move right")
        case .up: return L("向上交换或跨屏", "Swap or move up")
        case .down: return L("向下交换或跨屏", "Swap or move down")
        case .primary: return L("设为主窗口", "Make primary")
        case .next: return L("下一个窗口", "Next window")
        case .previous: return L("上一个窗口", "Previous window")
        case .stackNext: return L("堆叠中的下一个", "Next in stack")
        case .stackPrevious: return L("堆叠中的上一个", "Previous in stack")
        case .tab: return L("切换窗口", "Tab View")
        case .tabBack: return L("反向切换窗口", "Tab View backwards")
        case .grow: return L("放大窗口", "Grow window")
        case .shrink: return L("缩小窗口", "Shrink window")
        case .reset: return L("重置窗口尺寸", "Reset sizes")
        case .grid: return L("网格布局", "Grid")
        case .columns: return L("分列布局", "Columns")
        case .rows: return L("分行布局", "Rows")
        case .side: return L("侧栏布局", "Side")
        case .count1, .count2, .count3, .count4, .count5:
            return L("每屏窗口数", "Windows per display") + " · " + rawValue.suffix(1)
        case .float: return L("悬浮或重新平铺", "Float or tile")
        case .alwaysFloat: return L("始终悬浮同类窗口", "Always float similar windows")
        case .focus: return L("专注模式", "Focus")
        case .dim: return L("防窥模式", "No peek")
        case .clean: return L("纯净空间", "Clean Space")
        case .retile: return L("重新平铺", "Retile")
        }
    }

    fileprivate static let counts: [Action] = [.count1, .count2, .count3, .count4, .count5]
    fileprivate static let digits = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5]

    fileprivate func standard(_ prefix: KeyPrefix) -> Chord {
        let mods = prefix.flags
        let shifted = mods.union(mods.contains(.shift) ? .option : .shift)
        let numbered = mods.union(mods.contains(.command) ? .control : .command)
        switch self {
        case .toggle: return Chord(kVK_ANSI_T, mods)
        case .cheat: return Chord(kVK_ANSI_Slash, mods)
        case .left: return Chord(kVK_LeftArrow, mods)
        case .right: return Chord(kVK_RightArrow, mods)
        case .up: return Chord(kVK_UpArrow, mods)
        case .down: return Chord(kVK_DownArrow, mods)
        case .primary: return Chord(kVK_Return, mods)
        case .next: return Chord(kVK_ANSI_RightBracket, mods)
        case .previous: return Chord(kVK_ANSI_LeftBracket, mods)
        case .stackNext: return Chord(kVK_ANSI_Grave, mods)
        case .stackPrevious: return Chord(kVK_ANSI_Grave, shifted)
        case .tab: return Chord(kVK_Tab, .option)
        case .tabBack: return Chord(kVK_Tab, [.option, .shift])
        case .grow: return Chord(kVK_ANSI_Equal, mods)
        case .shrink: return Chord(kVK_ANSI_Minus, mods)
        case .reset: return Chord(kVK_ANSI_0, mods)
        case .grid: return Chord(kVK_ANSI_1, shifted)
        case .columns: return Chord(kVK_ANSI_2, shifted)
        case .rows: return Chord(kVK_ANSI_3, shifted)
        case .side: return Chord(kVK_ANSI_4, shifted)
        case .count1, .count2, .count3, .count4, .count5:
            return Chord(Self.digits[Self.counts.firstIndex(of: self)!], numbered)
        case .float: return Chord(kVK_ANSI_F, mods)
        case .alwaysFloat: return Chord(kVK_ANSI_F, shifted)
        case .focus: return Chord(kVK_ANSI_Z, mods)
        case .dim: return Chord(kVK_ANSI_D, mods)
        case .clean: return Chord(kVK_ANSI_P, mods)
        case .retile: return Chord(kVK_ANSI_R, mods)
        }
    }
}

fileprivate enum KeyPrefix: String, CaseIterable {
    case controlOption = "⌃⌥", optionCommand = "⌥⌘", controlShift = "⌃⇧"

    var flags: NSEvent.ModifierFlags {
        switch self {
        case .controlOption: return [.control, .option]
        case .optionCommand: return [.option, .command]
        case .controlShift: return [.control, .shift]
        }
    }
}

fileprivate struct Chord: Codable, Hashable {
    let key: Int
    let carbon: Int
    static let disabled = Chord(-1, [])

    init(_ key: Int, _ flags: NSEvent.ModifierFlags) {
        self.key = key
        self.carbon = (flags.contains(.control) ? controlKey : 0)
            | (flags.contains(.option) ? optionKey : 0)
            | (flags.contains(.shift) ? shiftKey : 0)
            | (flags.contains(.command) ? cmdKey : 0)
    }

    var flags: NSEvent.ModifierFlags {
        var result = NSEvent.ModifierFlags()
        if carbon & controlKey != 0 { result.insert(.control) }
        if carbon & optionKey != 0 { result.insert(.option) }
        if carbon & shiftKey != 0 { result.insert(.shift) }
        if carbon & cmdKey != 0 { result.insert(.command) }
        return result
    }

    private static let symbols: [Int: String] = [
        kVK_Tab: "⇥", kVK_Return: "↩", kVK_Space: "␣", kVK_LeftArrow: "←", kVK_RightArrow: "→",
        kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞",
        kVK_PageDown: "⇟", kVK_ANSI_KeypadEnter: "⌤", kVK_Help: "?", kVK_ANSI_Grave: "`",
        kVK_ANSI_KeypadDecimal: "⌨.", kVK_ANSI_KeypadMultiply: "⌨×", kVK_ANSI_KeypadDivide: "⌨÷",
        kVK_ANSI_KeypadPlus: "⌨+", kVK_ANSI_KeypadMinus: "⌨−", kVK_ANSI_KeypadEquals: "⌨=",
    ]
    static let functionKeys = [kVK_F1,kVK_F2,kVK_F3,kVK_F4,kVK_F5,kVK_F6,kVK_F7,kVK_F8,kVK_F9,kVK_F10,
                                kVK_F11,kVK_F12,kVK_F13,kVK_F14,kVK_F15,kVK_F16,kVK_F17,kVK_F18,kVK_F19,kVK_F20]

    var keyLabel: String {
        guard (0...255).contains(key) else { return "" }
        if let symbol = Self.symbols[key] { return symbol }
        if let i = Self.functionKeys.firstIndex(of: key) { return "F\(i + 1)" }
        if let label = translated(modifiers: 0)?.uppercased() {
            return (65...92).contains(key) ? "⌨" + label : label
        }
        return "#\(key)"
    }

    // Show the exact character that this Option combination normally types
    // on the user's input source, without observing any typing in other apps.
    var specialCharacter: String? {
        guard flags.contains(.option), flags.intersection([.control,.command]).isEmpty,
              Self.symbols[key] == nil, !Self.functionKeys.contains(key),
              let typed = translated(modifiers: carbon),
              typed.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        return typed
    }

    private func translated(modifiers: Int) -> String? {
        guard (0...255).contains(key) else { return nil }
        // Translate the physical key against the active keyboard, even during IME use.
        if let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
           let layout = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) {
            let data = Unmanaged<CFData>.fromOpaque(layout).takeUnretainedValue()
            if let bytes = CFDataGetBytePtr(data) {
                var state: UInt32 = 0
                var actual = 0
                var chars = [UniChar](repeating: 0, count: 8)
                let table = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)
                let status = UCKeyTranslate(table, UInt16(key), UInt16(kUCKeyActionDisplay), UInt32((modifiers >> 8) & 0xff), UInt32(LMGetKbdType()),
                                            UInt32(kUCKeyTranslateNoDeadKeysMask), &state, 8, &actual, &chars)
                if status == noErr, actual > 0 {
                    return String(utf16CodeUnits: chars, count: actual)
                }
            }
        }
        return nil
    }

    var label: String {
        guard key >= 0 else { return "" }
        var text = ""
        if flags.contains(.control) { text += "⌃" }
        if flags.contains(.option) { text += "⌥" }
        if flags.contains(.shift) { text += "⇧" }
        if flags.contains(.command) { text += "⌘" }
        return text + keyLabel
    }

    static func systemKeys() -> Set<Chord> {
        var result: Set<Chord> = [Chord(kVK_Tab, .command), Chord(kVK_Tab, [.shift, .command]),
                                  Chord(kVK_Escape, [.option, .command])]
        var array: Unmanaged<CFArray>?
        if CopySymbolicHotKeys(&array) == noErr,
           let items = array?.takeRetainedValue() as? [[String: Any]] {
            for item in items where item["kHISymbolicHotKeyEnabled"] as? Bool == true {
                if let key = item["kHISymbolicHotKeyCode"] as? Int,
                   let mods = item["kHISymbolicHotKeyModifiers"] as? Int {
                    var flags: NSEvent.ModifierFlags = []
                    if mods & controlKey != 0 { flags.insert(.control) }
                    if mods & optionKey != 0 { flags.insert(.option) }
                    if mods & shiftKey != 0 { flags.insert(.shift) }
                    if mods & cmdKey != 0 { flags.insert(.command) }
                    result.insert(Chord(key, flags))
                }
            }
        } else {
            result.insert(Chord(kVK_Space, .command))
            for key in [kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5] {
                result.insert(Chord(key, [.command,.shift]))
                result.insert(Chord(key, [.command,.shift,.control]))
            }
        }
        return result
    }
}

// Index only shortcut metadata while recording. No application windows or document titles are inspected.
private enum MenuShortcuts {
    static func scan(_ apps: [(pid_t, String)], until deadline: TimeInterval) -> [String: Set<String>] {
        var found = [String: Set<String>]()
        for (pid, name) in apps {
            guard ProcessInfo.processInfo.systemUptime < deadline else { break }
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, 0.06)
            var bar: CFTypeRef?
            guard AXUIElementCopyAttributeValue(app, kAXMenuBarAttribute as CFString, &bar) == .success,
                  let bar, CFGetTypeID(bar) == AXUIElementGetTypeID() else { continue }
            var queue = [bar as! AXUIElement]
            let end = min(deadline, ProcessInfo.processInfo.systemUptime + 0.14)
            let keys = [kAXChildrenAttribute, kAXMenuItemCmdCharAttribute, kAXMenuItemCmdModifiersAttribute,
                        kAXMenuItemCmdVirtualKeyAttribute] as CFArray
            var index = 0
            while index < min(queue.count, 750), ProcessInfo.processInfo.systemUptime < end {
                var values: CFArray?
                let item = queue[index]
                index += 1
                AXUIElementSetMessagingTimeout(item, 0.05)
                guard AXUIElementCopyMultipleAttributeValues(item, keys, [], &values) == .success,
                      let fields = values as? [Any], fields.count == 4 else { continue }
                if let children = fields[0] as? [AXUIElement] { queue.append(contentsOf: children.prefix(150)) }
                guard let mods = fields[2] as? Int else { continue }
                var flags: NSEvent.ModifierFlags = []
                if mods & 1 != 0 { flags.insert(.shift) }
                if mods & 2 != 0 { flags.insert(.option) }
                if mods & 4 != 0 { flags.insert(.control) }
                if mods & 8 == 0 { flags.insert(.command) }
                let mask = Chord(0, flags).carbon
                guard fields[3] is Int || !(fields[1] as? String ?? "").isEmpty else { continue }
                var value: CFTypeRef?
                AXUIElementCopyAttributeValue(item, kAXTitleAttribute as CFString, &value)
                let title = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let description = title.isEmpty ? name : name + " › " + String(title.prefix(42))
                if let ch = fields[1] as? String, !ch.isEmpty {
                    found["\(mask).\(ch.uppercased())", default: []].insert(description)
                }
                if let key = fields[3] as? Int {
                    found["\(mask).#\(key)", default: []].insert(description)
                }
            }
        }
        return found
    }
}

private let foldSignature: OSType = 0x466F6C64 // Fold
private let foldEventHandler: EventHandlerUPP = { _, event, context in
    guard let event, let context else { return OSStatus(eventNotHandledErr) }
    var key = EventHotKeyID()
    let result = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                   EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &key)
    guard result == noErr, key.signature == foldSignature else { return OSStatus(eventNotHandledErr) }
    let service = Unmanaged<Hotkeys>.fromOpaque(context).takeUnretainedValue()
    service.handle(key.id, pressed: GetEventKind(event) == UInt32(kEventHotKeyPressed))
    return noErr
}

final class Hotkeys: ObservableObject {
    var onAction: ((Action) -> Void)?
    var onSetup: ((String) -> Void)?

    @Published var enabled: Bool {
        didSet {
            defaults.set(enabled, forKey: "keys.enabled")
            stopRecording()
        }
    }
    @Published fileprivate var prefix: KeyPrefix {
        didSet {
            defaults.set(prefix.rawValue, forKey: "keys.prefix")
            stopRecording()
        }
    }
    @Published fileprivate private(set) var setupNames = [String: String]()
    @Published fileprivate private(set) var conflicts = [String: String]()
    @Published fileprivate private(set) var recording: String?
    @Published fileprivate private(set) var note = ""
    @Published fileprivate private(set) var alternatives = [Chord]()
    @Published fileprivate private(set) var pending: Chord?
    @Published fileprivate private(set) var conflictingGroups = Set<String>()
    private var defaults: UserDefaults
    private var overrides: [String: Chord]
    private var available = false
    // Pausing must release shortcuts to the foreground application.
    private(set) var tilingPaused = false
    func setTilingPaused(_ paused: Bool) {
        guard paused != tilingPaused else { return }
        tilingPaused = paused
        if available && recording == nil { refresh() }
    }
    func shouldRegister(_ id: String) -> Bool {
        !tilingPaused || id == Action.toggle.rawValue || id == Action.cheat.rawValue
    }
    private var handler: EventHandlerRef?
    private var refs = [EventHotKeyRef]()
    private var destinations = [UInt32: String]()
    private var identifier: UInt32 = 0
    private var pressedIDs = Set<UInt32>()
    private var localMonitor: Any?
    private var resignObserver: NSObjectProtocol?
    private var menuResults = [String: Set<String>]()
    private var currentScan: UUID?
    private var waitingForScan: Chord?
    private var guidePanel: NSPanel?
    private var guideClick: Any?
    private var outsideClick: Any?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        enabled = defaults.object(forKey: "keys.enabled") as? Bool ?? true
        prefix = KeyPrefix(rawValue: defaults.string(forKey: "keys.prefix") ?? "") ?? .controlOption
        overrides = defaults.data(forKey: "keys.overrides").flatMap {
            try? JSONDecoder().decode([String: Chord].self, from: $0)
        } ?? [:]
    }

    deinit {
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        hideGuide()
        unregister()
        if let handler { RemoveEventHandler(handler) }
    }

    var warning: String? {
        guard available, enabled else { return nil }
        if IsSecureEventInputEnabled() { return L("安全输入已开启，快捷键暂时停用", "Shortcuts paused during Secure Input") }
        if handler == nil { return L("无法监听快捷键", "Shortcut handler unavailable") }
        return conflicts.isEmpty ? nil : L("部分快捷键已被占用", "Some shortcuts are unavailable")
    }

    var tabModifiers: NSEvent.ModifierFlags {
        chord(Action.tab.rawValue).flags.intersection([.option, .control, .command])
    }

    func label(_ action: Action) -> String { chord(action.rawValue).label }
    func setupLabel(_ id: String) -> String { chord("setup." + id).label }
    func setAvailable(_ value: Bool) {
        guard available != value else { return }
        available = value
        stopRecording()
    }

    func updateSetups(_ names: [String: String]) {
        guard names != setupNames else { return }
        setupNames = names
        overrides = overrides.filter { !$0.key.hasPrefix("setup.") || names[String($0.key.dropFirst(6))] != nil }
        persist()
        stopRecording()
    }

    fileprivate var setupKeys: [String] {
        setupNames.sorted { $0.value.localizedStandardCompare($1.value) == .orderedAscending }.map { "setup." + $0.key }
    }

    private var keys: [String] { Action.allCases.map(\.rawValue) + setupKeys }
    fileprivate func name(_ id: String) -> String {
        Action(rawValue: id)?.hotkeyName ?? setupNames[String(id.dropFirst(6))] ?? ""
    }

    fileprivate func chord(_ id: String) -> Chord {
        overrides[id] ?? Action(rawValue: id)?.standard(prefix) ?? .disabled
    }
    fileprivate func customized(_ id: String) -> Bool { overrides[id] != nil }

    fileprivate func group(_ id: String) -> [String] {
        if Action.counts.map(\.rawValue).contains(id) { return Action.counts.map(\.rawValue) }
        if id == Action.tab.rawValue || id == Action.tabBack.rawValue { return [Action.tab.rawValue, Action.tabBack.rawValue] }
        return [id]
    }

    private func groupedKeys(_ input: Chord, id: String) -> [String: Chord] {
        let group = group(id)
        let pairs: [(String, Chord)] = group.enumerated().map { i, member in
            if input == .disabled { return (member, .disabled) }
            if group.count == 5 { return (member, Chord(Action.digits[i], input.flags)) }
            if group.count == 2 {
                var flags = input.flags.subtracting(.shift)
                if i == 1 { flags.insert(.shift) }
                return (member, Chord(input.key, flags))
            }
            return (member, input)
        }
        return Dictionary(uniqueKeysWithValues: pairs)
    }

    private func persist() {
        defaults.set(try? JSONEncoder().encode(overrides), forKey: "keys.overrides")
    }

    fileprivate func reset(_ id: String? = nil) {
        if let id {
            for member in group(id) { overrides[member] = nil }
        } else {
            overrides.removeAll()
            prefix = .controlOption
        }
        persist()
        stopRecording()
    }

    // The Carbon callback receives IDs for registered combinations only.
    fileprivate func handle(_ id: UInt32, pressed: Bool) {
        if !pressed { pressedIDs.remove(id); return }
        guard let key = destinations[id], available, enabled, recording == nil,
              !IsSecureEventInputEnabled(), pressedIDs.insert(id).inserted else { return }
        if guidePanel != nil {
            hideGuide()
            if key == Action.cheat.rawValue { return }
        }
        if let action = Action(rawValue: key) { onAction?(action) }
        else { onSetup?(String(key.dropFirst(6))) }
    }

    private func unregister() {
        for ref in refs { UnregisterEventHotKey(ref) }
        refs.removeAll()
        destinations.removeAll()
        pressedIDs.removeAll()
    }

    private func register(_ combo: Chord, for id: String?) -> Bool {
        guard available, enabled, (0...255).contains(combo.key), (0...65535).contains(combo.carbon) else { return false }
        var ref: EventHotKeyRef?
        identifier &+= 1
        let keyID = EventHotKeyID(signature: foldSignature, id: identifier)
        let status = RegisterEventHotKey(UInt32(combo.key), UInt32(combo.carbon), keyID, GetApplicationEventTarget(),
                                         OptionBits(kEventHotKeyExclusive), &ref)
        guard status == noErr, let ref else { return false }
        if let id {
            refs.append(ref)
            destinations[identifier] = id
        } else { UnregisterEventHotKey(ref) } // reservation probe during editing
        return true
    }

    private func refresh() {
        unregister()
        guard available, enabled, recording == nil else { conflicts = [:]; return }
        if handler == nil {
            var events = [UInt32(kEventHotKeyPressed), UInt32(kEventHotKeyReleased)].map {
                EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: $0)
            }
            InstallEventHandler(GetApplicationEventTarget(), foldEventHandler, 2, &events,
                                Unmanaged.passUnretained(self).toOpaque(), &handler)
        }
        guard handler != nil else { return }
        let system = Chord.systemKeys()
        var seen = [Chord: String]()
        var unavailable = [String: String]()
        // Changing the prefix must not displace previously customized bindings.
        for key in keys.filter(customized) + keys.filter({ !customized($0) }) {
            guard shouldRegister(key) else { continue }
            let combo = chord(key)
            guard combo != .disabled else { continue }
            if system.contains(combo) { unavailable[key] = L("macOS 保留", "Reserved by macOS") }
            else if let owner = seen[combo] { unavailable[key] = name(owner) }
            else if !register(combo, for: key) { unavailable[key] = L("其他应用已占用", "In use by another app") }
            else { seen[combo] = key }
        }
        conflicts = unavailable
    }

    // Recording has no global keyboard monitor. It ends as soon as the settings window loses focus.
    fileprivate func startRecording(_ id: String) {
        if recording != nil { stopRecording() }
        guard let window = NSApp.keyWindow else { return }
        recording = id
        unregister()
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak window] event in
            guard let self, event.window === window, window?.isKeyWindow == true else { return event }
            guard !event.isARepeat else { return nil }
            let key = Int(event.keyCode)
            if key == kVK_Escape { self.stopRecording() }
            else if key == kVK_Delete || key == kVK_ForwardDelete { self.save(.disabled) }
            else { self.tryCombo(Chord(key, event.modifierFlags)) }
            return nil
        }
        resignObserver = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: window,
                                                                 queue: .main) { [weak self] _ in self?.stopRecording() }
        alternatives = suggestions(for: chord(id), id: id)
        guard available, AXIsProcessTrusted() else { return }
        let scan = UUID()
        currentScan = scan
        let apps: [(pid_t, String)] = NSWorkspace.shared.runningApplications.compactMap {
            guard $0.activationPolicy == .regular, let name = $0.localizedName,
                  $0.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return nil }
            return ($0.processIdentifier, name)
        }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let results = MenuShortcuts.scan(apps, until: ProcessInfo.processInfo.systemUptime + 0.85)
            DispatchQueue.main.async {
                guard let self, self.currentScan == scan else { return }
                self.currentScan = nil
                self.menuResults = results
                if let attempt = self.waitingForScan { self.tryCombo(attempt) }
                else if self.recording == id { self.alternatives = self.suggestions(for: self.chord(id), id: id) }
            }
        }
    }

    fileprivate func stopRecording() {
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        localMonitor = nil
        resignObserver = nil
        currentScan = nil
        menuResults.removeAll()
        waitingForScan = nil
        recording = nil
        pending = nil
        conflictingGroups = []
        note = ""
        alternatives = []
        refresh()
    }

    private func menuUsers(_ combo: Chord) -> Set<String> {
        (menuResults["\(combo.carbon).\(combo.keyLabel)"] ?? []).union(menuResults["\(combo.carbon).#\(combo.key)"] ?? [])
    }

    private func suggestions(for input: Chord, id: String) -> [Chord] {
        guard available, enabled, recording != nil else { return [] }
        let count = group(id).count == 5
        let tab = group(id).count == 2
        let base = count ? kVK_ANSI_1 : (input == .disabled ? kVK_F6 : input.key)
        var masks: [NSEvent.ModifierFlags] = [[.control,.option], [.option,.command], [.control,.command],
                                             [.control,.option,.command], [.control,.shift], [.option,.shift,.command],
                                             [.control,.shift,.option], [.control,.option,.shift,.command]]
        if tab { masks.removeAll { $0.contains(.shift) } }
        var candidates = masks.map { Chord(base, $0) }
        if !count { candidates += Chord.functionKeys.map { Chord($0, tab ? .option : []) } }
        let reserved = Chord.systemKeys().union(keys.map { chord($0) })
        var result = [Chord]()
        for candidate in candidates {
            let members = groupedKeys(candidate, id: id).values
            guard members.allSatisfy({ !reserved.contains($0) && menuUsers($0).isEmpty && register($0, for: nil) }) else { continue }
            result.append(candidate)
            if result.count == 3 { break }
        }
        return result
    }

    fileprivate func tryCombo(_ input: Chord) {
        guard let id = recording else { return }
        pending = nil
        waitingForScan = nil
        conflictingGroups = []
        let isTab = group(id).count == 2
        let isCount = group(id).count == 5
        if isCount, !Action.digits.contains(input.key) {
            note = L("请按下修饰键和数字 1 到 5 中的任一个", "Use modifiers and any digit from 1 to 5")
            return
        }
        if input.flags.intersection([.option,.command,.control]).isEmpty && (isTab || !Chord.functionKeys.contains(input.key)) {
            note = L("请加上 ⌃、⌥ 或 ⌘", "Include ⌃, ⌥ or ⌘")
            return
        }
        if currentScan != nil {
            waitingForScan = input
            note = L("正在检查菜单快捷键…", "Checking menu shortcuts…")
            return
        }
        let combos = groupedKeys(input, id: id)
        let system = Chord.systemKeys()
        var users = Set<String>()
        for candidate in combos.values {
            if system.contains(candidate) || (available && enabled && !register(candidate, for: nil)) {
                note = candidate.label + " · " + (system.contains(candidate) ? L("macOS 保留", "Reserved by macOS") : L("其他应用已占用", "In use by another app"))
                alternatives = suggestions(for: input, id: id)
                return
            }
            users.formUnion(menuUsers(candidate))
        }
        var warnings = [String]()
        let others = keys.filter { combos[$0] == nil && combos.values.contains(chord($0)) }
        if !others.isEmpty {
            conflictingGroups = Set(others.flatMap { group($0) })
            warnings.append(L("将停用冲突的快捷键", "Disables conflicting shortcuts") + " · " + others.map(name).joined(separator: ", "))
        }
        if !users.isEmpty { warnings.append(L("应用菜单已使用", "Also used in menus") + " · " + users.sorted().joined(separator: ", ")) }
        if let character = input.specialCharacter {
            warnings.append(L("可能影响特殊字符输入", "May interfere with typing special characters") + " · “" + character + "”")
        }
        if warnings.isEmpty { save(input); return }
        alternatives = suggestions(for: input, id: id)
        pending = input
        note = input.label + " · " + warnings.joined(separator: "\n")
    }

    fileprivate func save(_ input: Chord) {
        guard let id = recording else { return }
        if input != .disabled {
            for other in conflictingGroups { overrides[other] = .disabled }
        }
        for (member, value) in groupedKeys(input, id: id) {
            overrides[member] = value == Action(rawValue: member)?.standard(prefix) ? nil : value
        }
        persist()
        stopRecording()
    }

    fileprivate var sections: [ShortcutSection] {
        var result = [
            ShortcutSection(L("常用", "General"), [.toggle,.cheat,.retile]),
            ShortcutSection(L("移动", "Move"), [.left,.right,.up,.down,.primary]),
            ShortcutSection(L("切换", "Switch"), [.next,.previous,.stackNext,.stackPrevious,.tab,.tabBack]),
            ShortcutSection(L("调整大小", "Resize"), [.grow,.shrink,.reset]),
            ShortcutSection(L("布局", "Layout"), [.grid,.columns,.rows,.side,.count1]),
            ShortcutSection(L("窗口模式", "Window modes"), [.float,.alwaysFloat,.focus,.dim,.clean])
        ]
        if !setupNames.isEmpty { result.append(ShortcutSection(L("工作场景", "Setups"), ids: setupKeys)) }
        return result
    }

    fileprivate func displayName(_ id: String) -> String {
        id == Action.count1.rawValue ? L("每屏窗口数", "Windows per display") : name(id)
    }
    fileprivate func displayKeys(_ id: String) -> String {
        let label = chord(id).label
        if label.isEmpty { return L("未设置", "Off") }
        return id == Action.count1.rawValue ? label + "–5" : label
    }

    func showCheatSheet() {
        if guidePanel != nil { hideGuide(); return }
        if recording != nil { stopRecording() }
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main else { return }
        let area = screen.visibleFrame
        let width = min(740, area.width - 32)
        let panel = ShortcutPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                  backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.hidesOnDeactivate = false
        let content = ShortcutGuide(hotkeys: self, width: width, height: min(572, area.height - 36))
        let hosting = NSHostingView(rootView: content)
        panel.contentView = hosting
        let size = hosting.fittingSize
        panel.setFrame(CGRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2,
                              width: size.width, height: size.height).integral, display: true)
        guidePanel = panel
        let buttons: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        outsideClick = NSEvent.addGlobalMonitorForEvents(matching: buttons) { [weak self] _ in self?.hideGuide() }
        guideClick = NSEvent.addLocalMonitorForEvents(matching: buttons.union(.keyDown)) { [weak self] event in
            if event.type == .keyDown {
                if event.keyCode == kVK_Escape { self?.hideGuide(); return nil }
                return event
            }
            let clickedGuide = event.window === self?.guidePanel
            self?.hideGuide()
            return clickedGuide ? nil : event
        }
        panel.makeKeyAndOrderFront(nil)
    }

    private func hideGuide() {
        if let guideClick { NSEvent.removeMonitor(guideClick) }
        if let outsideClick { NSEvent.removeMonitor(outsideClick) }
        guideClick = nil
        outsideClick = nil
        guidePanel?.orderOut(nil)
        guidePanel?.contentView = nil
        guidePanel = nil
    }
}

private final class ShortcutPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

fileprivate struct ShortcutSection: Identifiable {
    let id: String
    let ids: [String]
    init(_ title: String, _ actions: [Action]) { self.init(title, ids: actions.map(\.rawValue)) }
    init(_ title: String, ids: [String]) { id = title; self.ids = ids }
}

private struct ShortcutGuide: View {
    @ObservedObject var hotkeys: Hotkeys
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        VStack(spacing: 15) {
            HStack(spacing: 10) {
                Image(systemName: "keyboard").font(.title2)
                Text(L("快捷键速查表", "Shortcut guide")).font(.title2.weight(.semibold))
                Spacer()
                Text(L("按 Esc 或点按任意位置关闭", "Press Esc or click to dismiss")).foregroundStyle(.secondary)
            }
            Divider()
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 30, alignment: .top),
                                         count: width > 550 ? 2 : 1), alignment: .leading, spacing: 16) {
                    ForEach(hotkeys.sections) { section in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(section.id).font(.headline).foregroundStyle(.tint).padding(.bottom, 2)
                            ForEach(section.ids, id: \.self) { id in
                                HStack {
                                    Text(hotkeys.displayName(id)).lineLimit(1)
                                    Spacer(minLength: 4)
                                    Text(hotkeys.displayKeys(id)).font(.system(size: 13, weight: .medium, design: .rounded))
                                        .padding(.horizontal, 6).frame(height: 21)
                                        .background(.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 5))
                                }
                                .opacity(hotkeys.chord(id) == .disabled || hotkeys.conflicts[id] != nil ? 0.44 : 1)
                            }
                        }
                    }
                }
            }
        }
        .padding(24)
        .frame(width: width, height: height)
        .background(.thickMaterial, in: RoundedRectangle(cornerRadius: 23, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 23, style: .continuous).strokeBorder(.primary.opacity(0.14)))
    }
}

struct KeyboardSettings: View {
    @ObservedObject var hotkeys: Hotkeys
    var spotlight: Action? = nil
    @State private var confirmReset = false

    var body: some View {
        ScrollViewReader { scroll in
            shortcuts
                .onChange(of: spotlight, initial: true) { _, action in
                    guard let action else { return }
                    DispatchQueue.main.async { scroll.scrollTo(action.rawValue, anchor: .center) }
                }
        }
    }

    private var shortcuts: some View {
        Form {
            Section {
                Toggle(L("键盘快捷键", "Keyboard shortcuts"), isOn: $hotkeys.enabled)
                    .toggleStyle(.switch)
                if let warning = hotkeys.warning {
                    Label(warning, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
                Picker(L("默认修饰键", "Shortcut prefix"), selection: $hotkeys.prefix) {
                    ForEach(KeyPrefix.allCases, id: \.self) { value in Text(value.rawValue).tag(value) }
                }.pickerStyle(.segmented).disabled(hotkeys.recording != nil)
                HStack {
                    Button(L("显示速查表", "Show shortcut guide")) { hotkeys.showCheatSheet() }
                    Spacer()
                    Button(L("全部还原", "Reset all")) { confirmReset = true }
                }
            } footer: {
                Text(L("点按快捷键进行修改。更换默认修饰键会保留单独修改过的快捷键。", "Select a shortcut to change it. Custom shortcuts keep their keys when you change the prefix."))
            }
            ForEach(hotkeys.sections) { section in
                Section(section.id) {
                    ForEach(section.ids.filter { $0 != Action.tabBack.rawValue }, id: \.self) { id in
                        shortcutRow(id)
                            .background {
                                if spotlight?.rawValue == id {
                                    RoundedRectangle(cornerRadius: 8).fill(Color.accentColor.opacity(0.16))
                                        .padding(-6)
                                }
                            }.id(id)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onDisappear { if hotkeys.recording != nil { hotkeys.stopRecording() } }
        .alert(L("还原所有快捷键？", "Reset all shortcuts?"), isPresented: $confirmReset) {
            Button(L("取消", "Cancel"), role: .cancel) {}
            Button(L("还原", "Reset"), role: .destructive) { hotkeys.reset() }
        } message: {
            Text(L("自定义组合键和工作场景快捷键将被清除。", "This clears custom bindings and setup shortcuts."))
        }
    }

    @ViewBuilder fileprivate func shortcutRow(_ id: String) -> some View {
        let active = hotkeys.recording == id
        let conflicts = hotkeys.group(id).compactMap { key in
            hotkeys.conflicts[key].map { hotkeys.chord(key).label + " · " + $0 }
        }
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(hotkeys.displayName(id)).lineLimit(2)
                    if id == Action.tab.rawValue, hotkeys.chord(id) != .disabled {
                        Text(L("反向切换", "Backwards") + " · " + hotkeys.label(.tabBack))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button {
                    if active { hotkeys.stopRecording() } else { hotkeys.startRecording(id) }
                } label: {
                    HStack {
                        Text(active ? L("请按组合键…", "Press keys…") : hotkeys.displayKeys(id))
                            .font(.system(size: 13, weight: .medium, design: .rounded))
                        Spacer()
                        Image(systemName: active ? "xmark" : "pencil").foregroundStyle(.secondary)
                    }.frame(width: 123)
                }
                .foregroundStyle(active ? Color.accentColor : Color.primary)
                .opacity(active || conflicts.isEmpty ? 1 : 0.55)
                .accessibilityLabel(hotkeys.displayName(id))
                Button { hotkeys.reset(id) } label: { Image(systemName: "arrow.counterclockwise") }
                    .buttonStyle(.borderless).help(L("恢复默认", "Restore default"))
                    .disabled(!hotkeys.customized(id)).opacity(hotkeys.customized(id) ? 1 : 0)
            }
            if active { recordingOptions }
            else if !conflicts.isEmpty {
                Text(conflicts.joined(separator: " · ")).font(.caption).foregroundStyle(.orange)
            }
        }
    }

    private var recordingOptions: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L("Esc 取消，Delete 停用", "Esc cancels. Delete turns it off.")).foregroundStyle(.secondary)
                Spacer()
                Button(L("停用", "Turn off")) { hotkeys.save(.disabled) }
                Button(L("取消", "Cancel")) { hotkeys.stopRecording() }
            }
            if !hotkeys.note.isEmpty {
                Text(hotkeys.note).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            if let pending = hotkeys.pending {
                Button(L("仍然使用", "Use anyway")) { hotkeys.save(pending) }
            }
            if !hotkeys.alternatives.isEmpty {
                HStack {
                    Text(L("可用组合", "Suggestions")).foregroundStyle(.secondary)
                    ForEach(hotkeys.alternatives, id: \.self) { candidate in
                        Button(candidate.label) { hotkeys.tryCombo(candidate) }
                    }
                }
            }
        }.font(.callout).controlSize(.small)
    }
}

/// Shares validation and conflict resolution with the Keyboard settings page.
/// Editing in the setup card keeps the target visible even for a long list.
struct SetupShortcutEditor: View {
    @ObservedObject var hotkeys: Hotkeys
    let id: String
    let done: () -> Void
    private var bindingID: String { "setup." + id }
    var body: some View {
        KeyboardSettings(hotkeys: hotkeys).shortcutRow(bindingID)
            .onAppear {
                guard hotkeys.setupNames[id] != nil else { done(); return }
                hotkeys.startRecording(bindingID)
            }
            .onChange(of: hotkeys.recording) { previous, current in
                if previous == bindingID && current != bindingID { done() }
            }
            .onDisappear {
                if hotkeys.recording == bindingID { hotkeys.stopRecording() }
            }
    }
}
