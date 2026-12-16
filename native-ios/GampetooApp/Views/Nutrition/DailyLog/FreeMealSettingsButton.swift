import SwiftUI
import GampetooCore

/// Body of the free-meal count modal (`FreeMealSettingsButton.tsx`): title, a `selector-pill` stepper (1...n),
/// "ذخیره" (turns into "ذخیره شد ✅") and "بستن". lucide `Minus`/`Plus` -> SF `minus`/`plus`.
///
/// - Parameters:
///   - initialCount: current weekly count.
///   - onSave: called with the chosen count (>= 1); the caller persists it.
///   - onClose: "بستن".
public struct FreeMealCountSettingsContent: View {
    public let initialCount: Int
    public let onSave: (Int) -> Void
    public let onClose: () -> Void

    @State private var count: Int
    @State private var saved = false

    public init(initialCount: Int, onSave: @escaping (Int) -> Void, onClose: @escaping () -> Void) {
        self.initialCount = initialCount
        self.onSave = onSave
        self.onClose = onClose
        _count = State(initialValue: max(1, initialCount))
    }

    public var body: some View {
        VStack(spacing: 0) {
            Text("تعداد وعده آزاد هفته خودتو مشخص کن")
                .font(GampetooFont.font(size: 18, weight: .bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)

            HStack {
                Button { count = max(1, count - 1) } label: {
                    Image(systemName: "minus").font(.system(size: 18, weight: .medium)).foregroundStyle(.white)
                        .frame(width: 28, height: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Spacer(minLength: 0)
                Text(DateUtility.toPersianDigits(String(count)))
                    .font(GampetooFont.font(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                Spacer(minLength: 0)
                Button { count += 1 } label: {
                    Image(systemName: "plus").font(.system(size: 18, weight: .medium)).foregroundStyle(.white)
                        .frame(width: 28, height: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(8)
            .frame(maxWidth: 180)
            .gampetooSelectorPill(cornerRadius: 12)
            .padding(.top, 20)

            VStack(spacing: 12) {
                QAPrimaryButton(title: saved ? "ذخیره شد ✅" : "ذخیره") {
                    onSave(count)
                    saved = true
                }
                QAGhostButton(title: "بستن", action: onClose)
            }
            .padding(.top, 24)
        }
    }
}

/// Port of `FreeMealSettingsButton.tsx`: a full-width `glass-panel` row "🍕 وعده آزاد" with a chevron that opens
/// `FreeMealCountSettingsContent` in a `.gampetooModal` and persists via `FreeMealSettingsStore`.
///
/// The modal is attached to this view with `.gampetooModal`, so host the button where its overlay may fill the screen
/// (or use `FreeMealCountSettingsContent` in your own modal).
public struct FreeMealSettingsButton: View {
    @Environment(GampetooStore.self) private var store
    @State private var open = false

    public init() {}

    public var body: some View {
        _ = store.revision
        return Button {
            withAnimation(.easeOut(duration: 0.2)) { open = true }
        } label: {
            HStack {
                Text("🍕 وعده آزاد")
                    .font(GampetooFont.font(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(Color(red: 228 / 255, green: 228 / 255, blue: 231 / 255))
            }
            .padding(16)
            .frame(maxWidth: .infinity)
            .gampetooGlassPanel(cornerRadius: 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(GampetooPressScaleStyle(scale: 0.974))
        .gampetooModal(isPresented: $open) {
            FreeMealCountSettingsContent(
                initialCount: FreeMealEngine(store: store.kvStore).weeklyCount(username: store.currentUsername ?? ""),
                onSave: { count in
                    guard let username = store.currentUsername else { return }
                    FreeMealSettingsStore.setWeeklyCount(count, store: store.kvStore, username: username)
                    store.notifyMutation(baseKey: SyncKeys.freeMealSettings)
                },
                onClose: { withAnimation(.easeOut(duration: 0.2)) { open = false } }
            )
        }
    }
}
