import SwiftUI
import GampetooCore

/// Forwards the APNs device token to `GampetooNotifications`.
final class GampetooAppDelegate: NSObject, UIApplicationDelegate {
    @MainActor static var store: GampetooStore?

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Task { @MainActor in
            guard let store = Self.store else { return }
            GampetooNotifications.shared.didRegister(deviceToken: deviceToken, store: store)
        }
    }
}

@main
struct GampetooNativeApp: App {
    @UIApplicationDelegateAdaptor(GampetooAppDelegate.self) private var appDelegate
    @State private var store: GampetooStore

    init() {
        GampetooFont.registerBundledFonts()
        let info = Bundle.main.infoDictionary
        let rawUrl = (info?["SUPABASE_URL"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let rawAnon = (info?["SUPABASE_ANON_KEY"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let config = SupabaseConfig(urlString: rawUrl, anonKey: rawAnon)

        self._store = State(initialValue: GampetooStore(
            kvStore: FileKeyValueStore.defaultStore(),
            supabaseConfig: config
        ))

        GampetooWatchSessionManager.shared.activate()
    }

    var body: some Scene {
        WindowGroup {
            RootShellView()
                .environment(store)
                .onAppear { GampetooAppDelegate.store = store }
        }
    }
}
