import SwiftUI
import GampetooCore

@main
struct GampetooNativeApp: App {
    @State private var store: GampetooStore

    init() {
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
        }
    }
}
