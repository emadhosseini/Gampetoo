import SwiftUI
import GampetooCore

/// Port of `WhatsNewModal.tsx`: card content for `.gampetooModal`.
struct WhatsNewSheet: View {
    let version: String
    let highlights: [String]
    let onClose: () -> Void

    init(
        version: String = WhatsNewSheet.currentVersion,
        highlights: [String]? = nil,
        onClose: @escaping () -> Void
    ) {
        self.version = version
        self.highlights = highlights ?? GampetooChangelog.highlights(for: version)
        self.onClose = onClose
    }

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    var body: some View {
        VStack(spacing: 0) {
            Text("🎉 تغییرات این نسخه")
                .font(GampetooFont.font(size: 18, weight: .bold))
            Text(version)
                .font(GampetooFont.font(size: 12, weight: .regular))
                .environment(\.layoutDirection, .leftToRight)
                .padding(.top, 4)

            VStack(spacing: 12) {
                ForEach(highlights, id: \.self) { item in
                    Text(item)
                        .font(GampetooFont.font(size: 14, weight: .regular))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .gampetooGlassChip(cornerRadius: 12)
                }
            }
            .padding(.top, 16)

            Button(action: onClose) {
                Text("متوجه شدم")
                    .font(GampetooFont.font(size: 18, weight: .bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .gampetooGlassAction(cornerRadius: 16)
            }
            .buttonStyle(GampetooPressScaleStyle())
            .padding(.top, 24)
        }
        .foregroundStyle(.white)
        .environment(\.layoutDirection, .rightToLeft)
    }
}

/// Port of `WhatsNewNotifier.tsx` + `whatsNewManager`: attach once to the signed-in root (inside or next to
/// `.gampetooModalHost()`). Opens `WhatsNewSheet` once per version upgrade; a first launch only records the version.
private struct WhatsNewNotifierModifier: ViewModifier {
    @Environment(GampetooStore.self) private var store
    @State private var open = false

    func body(content: Content) -> some View {
        content
            .gampetooModal(isPresented: $open) {
                WhatsNewSheet { open = false }
            }
            .task(id: store.currentUsername) {
                guard let username = store.currentUsername, !username.isEmpty else { return }
                let version = WhatsNewSheet.currentVersion
                if WhatsNewLogic.evaluate(
                    store: store.kvStore, username: username, current: version,
                    highlights: GampetooChangelog.highlights(for: version)
                ) {
                    open = true
                }
            }
    }
}

extension View {
    func whatsNewNotifier() -> some View { modifier(WhatsNewNotifierModifier()) }
}
