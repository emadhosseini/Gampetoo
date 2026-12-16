import SwiftUI
import GampetooCore

/// Port of `src/pages/NutritionPage.tsx` — the content of the "برنامه غذایی" panel (no pill tab bar / pager).
///
/// Plan pick: before the program's start date the rest plan with the title "تغذیه در روز بدون برنامه ورزشی",
/// afterwards today's workout/rest plan (`ProgramEngine.currentMealPlan`). Meals shown: enabled, non-empty,
/// not hidden by the meal-display settings. Layout: `space-y-6 px-4 py-6` (24pt gaps, 16pt/24pt padding).
///
/// Order: header (pencil -> `onEditPlan`) · import button -> `onImportText` · green "logged" banner (2.5s)
/// · meal cards (or the "no plan" panel) · substitutions (read live from the seed plan) · free-meal card.
/// Tapping a food opens `LogPlanFoodModalContent` in a `GampetooModalOverlay` presented as `.overlay`.
///
/// Navigation/modals owned elsewhere are callbacks: `onEditPlan` (web `/settings/nutrition/<type>`),
/// `onOpenNutritionSettings` (`/settings/nutrition`), `onImportText` (`PlanTextImportModal`, not ported here).
/// Lucide icons -> SF Symbols: FileText `doc.text`, Pencil `pencil`, CheckCircle2 `checkmark.circle`,
/// ChevronDown `chevron.down`, Search `magnifyingglass`, X `xmark`.
public struct MealPlanTabContent: View {
    @Environment(GampetooStore.self) private var store

    public var scrollable: Bool
    public var onEditPlan: ((MealPlanType) -> Void)?
    public var onOpenNutritionSettings: (() -> Void)?
    public var onImportText: ((MealPlanType) -> Void)?

    @State private var picked: PlanFoodPick?
    @State private var justLogged: String?
    @State private var bannerTask: Task<Void, Never>?

    public init(
        scrollable: Bool = true,
        onEditPlan: ((MealPlanType) -> Void)? = nil,
        onOpenNutritionSettings: (() -> Void)? = nil,
        onImportText: ((MealPlanType) -> Void)? = nil
    ) {
        self.scrollable = scrollable
        self.onEditPlan = onEditPlan
        self.onOpenNutritionSettings = onOpenNutritionSettings
        self.onImportText = onImportText
    }

    public var body: some View {
        Group {
            if scrollable {
                ScrollView(.vertical, showsIndicators: false) { content }
            } else {
                content
            }
        }
        .gampetooModal(isPresented: Binding(get: { picked != nil }, set: { if !$0 { picked = nil } })) {
            if let pick = picked {
                LogPlanFoodModalContent(pick: pick, onLogged: showLogged, onClose: { picked = nil })
                    .id(pick.id)
            }
        }
    }

    private func showLogged(_ name: String) {
        justLogged = name
        bannerTask?.cancel()
        bannerTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if !Task.isCancelled { justLogged = nil }
        }
    }

    @ViewBuilder
    private var content: some View {
        if let data = store.planTabPlan() {
            VStack(spacing: 24) {
                WorkoutHeaderView(
                    title: data.title,
                    onEditWorkout: onEditPlan.map { cb in { cb(data.plan.type) } },
                    editLabel: "تغییر برنامه غذایی")

                importButton(data.plan.type)

                if data.meals.isEmpty {
                    emptyPanel
                } else {
                    if let name = justLogged {
                        Text("«\(name)» به غذاهای خورده‌شده اضافه شد ✅")
                            .font(GampetooFont.font(size: 14, weight: .bold))
                            .foregroundStyle(PlanColors.green400)
                            .multilineTextAlignment(.center)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(PlanColors.green500.opacity(0.15)))
                    }

                    ForEach(data.meals) { meal in
                        PlanMealCard(meal: meal, onSelectFood: { m, f in picked = PlanFoodPick(meal: m, food: f) })
                    }

                    PlanSubstitutionsCard(
                        substitutions: store.nutritionEngine.seedSubstitutions(for: data.plan.type))

                    PlanFreeMealCard()
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 24)
            .frame(maxWidth: 768)
            .frame(maxWidth: .infinity)
        }
    }

    private func importButton(_ type: MealPlanType) -> some View {
        Button { onImportText?(type) } label: {
            HStack(spacing: 8) {
                Image(systemName: "doc.text").font(.system(size: 16, weight: .regular)).frame(width: 18, height: 18)
                Text("نوشتن برنامه با متن").font(GampetooFont.font(size: 16, weight: .bold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(PlanGlassTapStyle(cornerRadius: 16))
    }

    private var emptyPanel: some View {
        VStack(spacing: 0) {
            Text("شما برنامه غذایی انتخاب نکردین")
                .font(GampetooFont.font(size: 16, weight: .regular))
                .foregroundStyle(.white)
            Button { onOpenNutritionSettings?() } label: {
                Text("رفتن به تنظیمات برنامه غذایی")
                    .font(GampetooFont.font(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .gampetooGlassAction(cornerRadius: 12)
            }
            .buttonStyle(GampetooPressScaleStyle())
            .padding(.top, 16)
        }
        .multilineTextAlignment(.center)
        .padding(24)
        .frame(maxWidth: .infinity)
        .gampetooGlassPanel(cornerRadius: 16)
    }
}

/// Bare `glass-tap` (no resting fill): on press scales to 0.974 and shows the iOS pressed panel tint
/// (black 22%, rim white 22%).
struct PlanGlassTapStyle: ButtonStyle {
    let cornerRadius: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).fill(Color.black.opacity(0.22))
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.5)
                }
                .opacity(configuration.isPressed ? 1 : 0)
            )
            .scaleEffect(configuration.isPressed ? 0.974 : 1)
            .animation(.spring(response: 0.26, dampingFraction: 0.6), value: configuration.isPressed)
    }
}
