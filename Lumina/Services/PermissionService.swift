import SwiftUI
import LocalAuthentication
#if os(iOS)
import PhotosUI
#endif

enum SystemSettings {
    @MainActor static func openPhotoPermissions() {
        #if os(iOS)
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
        #else
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Photos") { NSWorkspace.shared.open(url) }
        #endif
    }

    @MainActor static func presentLimitedPicker() {
        #if os(iOS)
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        guard var vc = scene?.keyWindow?.rootViewController else { return }
        while let p = vc.presentedViewController { vc = p }
        PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: vc)
        #endif
    }
}

enum BiometricLock {
    static func authenticate(reason: String) async -> (ok: Bool, message: String?) {
        let ctx = LAContext()
        var err: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &err) else {
            return (false, err?.localizedDescription ?? "Set a device passcode first.")
        }
        do { return (try await ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason), nil) }
        catch { return (false, error.localizedDescription) }
    }
}
