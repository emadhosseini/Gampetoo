import SwiftUI
import GampetooCore

/// Port of `NutritionPlanLibraryPage` (`/settings/nutrition`): "برنامه غذایی" with the workout-day plan,
/// rest-day plan and free-meal (weekly count) rows. Page content only (`space-y-4 px-5 pb-5 pt-10`);
/// the caller embeds it in the settings navigation. Requires `GampetooStore` in the environment.
public struct NutritionPlanLibraryView: View {
    private let onBack: () -> Void
    private let onOpenPlan: (MealPlanType) -> Void

    /// - Parameters:
    ///   - onBack: back chip (web `navigateBackSafely(navigate, "/settings/nutrition")`).
    ///   - onOpenPlan: a plan row was tapped (web `/settings/nutrition/workout` or `/rest`).
    public init(onBack: @escaping () -> Void, onOpenPlan: @escaping (MealPlanType) -> Void) {
        self.onBack = onBack
        self.onOpenPlan = onOpenPlan
    }

    @State private var freeMealOpen = false

    public var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                PlanPageHeader(title: "برنامه غذایی", titleSize: 24, onBack: onBack)

                VStack(spacing: 12) {
                    PlanLibraryRow(title: "برنامه غذایی روزهای تمرین") { onOpenPlan(.workout) }
                    PlanLibraryRow(title: "برنامه غذایی روزهای استراحت") { onOpenPlan(.rest) }
                    PlanLibraryRow(title: "🍕 وعده آزاد") { freeMealOpen = true }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 40)
            .padding(.bottom, 20)
        }
        .scrollBounceBehavior(.basedOnSize)
        .environment(\.layoutDirection, .rightToLeft)
        .gampetooModal(isPresented: $freeMealOpen) {
            FreeMealSettingsContent(onClose: { freeMealOpen = false })
        }
    }
}

/// `glass-panel flex w-full items-center justify-between rounded-2xl p-4` with `h2 text-lg font-semibold`
/// and a `ChevronRight h-5 w-5 text-zinc-200`.
private struct PlanLibraryRow: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .font(GampetooFont.font(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(PlanEditorColors.zinc200)
                    .frame(width: 20, height: 20)
            }
            .padding(16)
            .frame(maxWidth: .infinity)
            .gampetooGlassPanel(cornerRadius: 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(GampetooPressScaleStyle())
    }
}

/// Port of `FreeMealSettingsButton`'s modal: "تعداد وعده آزاد هفته خودتو مشخص کن" with a −/count/+ stepper
/// (min 1) saved to `emad-free-meal-settings`.
struct FreeMealSettingsContent: View {
    @Environment(GampetooStore.self) private var store
    let onClose: () -> Void

    @State private var count = 1
    @State private var saved = false
    @State private var loaded = false

    private var username: String { store.currentUsername ?? "" }

    var body: some View {
        VStack(spacing: 0) {
            Text("تعداد وعده آزاد هفته خودتو مشخص کن")
                .font(GampetooFont.font(size: 18, weight: .bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)

            HStack {
                Button { count = max(1, count - 1) } label: {
                    Image(systemName: "minus").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 24, height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("کم کردن")

                Spacer()
                Text(QuickAddSupport.faNumber(Double(count)))
                    .font(GampetooFont.font(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                Spacer()

                Button { count += 1 } label: {
                    Image(systemName: "plus").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 24, height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("اضافه کردن")
            }
            .padding(8)
            .frame(maxWidth: 180)
            .gampetooSelectorPill(cornerRadius: 12)
            .padding(.top, 20)

            VStack(spacing: 12) {
                QAPrimaryButton(title: saved ? "ذخیره شد ✅" : "ذخیره") {
                    FreeMealSettingsStore.setWeeklyCount(count, store: store.kvStore, username: username)
                    store.notifyMutation(baseKey: SyncKeys.freeMealSettings)
                    saved = true
                }
                QAGhostButton(title: "بستن", action: onClose)
            }
            .padding(.top, 24)
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            count = FreeMealSettingsStore.weeklyCount(store: store.kvStore, username: username)
            saved = false
        }
    }
}
