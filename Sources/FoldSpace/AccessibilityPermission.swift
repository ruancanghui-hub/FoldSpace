import AppKit
import ApplicationServices

/// The prompt is asynchronous. Never treat opening System Settings, a previous
/// grant, or a successful reset as proof that this process is trusted.
struct PermissionCheck {
    enum Result: Equatable { case granted, request, waiting }
    enum Feedback { case none, waiting, notRecognized, resetFailed, restartFailed }
    var prompted = false

    mutating func request(isTrusted: () -> Bool, prompt: () -> Bool) -> Result {
        if isTrusted() { return .granted }
        if prompted { return .waiting }
        prompted = true
        return prompt() ? .granted : .request
    }

    static func resetArguments(bundleID: String?, confirmed: Bool, trusted: Bool) -> [String]? {
        guard bundleID == "com.foldspace.desktop", confirmed, !trusted else { return nil }
        return ["reset", "Accessibility", "com.foldspace.desktop"]
    }

    static func shouldResume(ready: Bool, pending: Bool, trusted: Bool) -> Bool {
        pending || (ready && !trusted)
    }
}

extension Manager {
    var accessPath: String { Bundle.main.bundleURL.path }
    var resumeAccess: Bool {
        PermissionCheck.shouldResume(ready:ready,pending:pendingPermission,trusted:trusted)
    }
    func presentAccess() {
        recheckTrust()
        if !trusted { showAccess() }
    }

    /// Used on return from Settings and just before committing the welcome tour.
    @discardableResult
    func recheckTrust(report: Bool = false) -> Bool {
        let allowed = AXIsProcessTrusted()
        if trusted != allowed { trusted = allowed }
        if allowed {
            if permissionFeedback != .none { permissionFeedback = .none }
            permissionCheck.prompted = false
            if ready && pendingPermission { pendingPermission = false }
        } else if report {
            permissionFeedback = .notRecognized
        }
        return allowed
    }

    func requestAccess() {
        let result = permissionCheck.request(isTrusted: { AXIsProcessTrusted() }, prompt: {
            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            return AXIsProcessTrustedWithOptions([key:true] as CFDictionary)
        })
        if result != .granted {
            pendingPermission = true
            permissionFeedback = .waiting
        }
        if result == .waiting { openAccessSettings() }
        refresh()
    }

    func openAccessSettings() {
        guard !recheckTrust() else { refresh(); return }
        pendingPermission = true
        permissionCheck.prompted = true
        permissionFeedback = .waiting
        if let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func revealApp() {
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }

    func resetAccessAfterConfirmation() {
        guard !resettingAccess, !recheckTrust() else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L("仅重置 FoldSpace 的辅助功能权限？","Reset Accessibility for FoldSpace only?")
        alert.informativeText = L("将移除这项授权记录。你需要重新允许 FoldSpace。其他应用和已保存的布局不受影响。","This removes the permission record. You must allow FoldSpace again. Other apps and saved layouts are unaffected.")
        alert.addButton(withTitle:L("取消","Cancel"))
        alert.addButton(withTitle:L("重置并重新申请","Reset and request again"))
        let confirmed = alert.runModal() == .alertSecondButtonReturn
        guard let args = PermissionCheck.resetArguments(bundleID:Bundle.main.bundleIdentifier,
                confirmed:confirmed,trusted:AXIsProcessTrusted()) else { refresh(); return }
        resettingAccess = true
        let reset = Process()
        reset.executableURL = URL(fileURLWithPath:"/usr/bin/tccutil")
        reset.arguments = args
        reset.standardOutput = FileHandle.nullDevice
        reset.standardError = FileHandle.nullDevice
        reset.terminationHandler = { [weak self] task in
            let ok = task.terminationReason == .exit && task.terminationStatus == 0
            DispatchQueue.main.async {
                guard let self else { return }
                self.resettingAccess = false
                guard ok else { self.permissionFeedback = .resetFailed; return }
                self.permissionCheck.prompted = false
                self.requestAccess()
            }
        }
        do { try reset.run() }
        catch { resettingAccess = false; permissionFeedback = .resetFailed }
    }
}
