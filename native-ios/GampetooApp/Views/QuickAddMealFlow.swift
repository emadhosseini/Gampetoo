import SwiftUI
import GampetooCore

/// Port of `useQuickAddMealFlow`: the "افزودن غذا" flow.
///
///     .quickAddMealFlow(trigger: $quickAddOpen)
///
/// When `trigger` flips to true it is reset to false and the flow starts:
/// per-meal tracking -> meal picker -> overview; daily tracking -> overview of the daily slot.
/// The overview offers single foods (`AddMealEntryContent`), AI (`AiMealEntryContent`) and manual macros
/// (`ManualMacroEntryContent`). Every logged entry goes through `NutritionEngine.addLoggedFood`,
/// which bumps `GampetooStore.revision`, so callers need no `onChange`.
struct QuickAddMealFlow: ViewModifier {
    @Environment(GampetooStore.self) private var store
    @Binding var trigger: Bool
    var dateISO: String = DateUtility.todayLocalISO()

    private enum Step: Equatable {
        case pickMeal
        case overview(MealSlot)
        case add(MealSlot)
        case ai(MealSlot)
        case manual(MealSlot)
    }

    @State private var step: Step?

    private var isPresented: Binding<Bool> {
        Binding(get: { step != nil }, set: { if !$0 { step = nil } })
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: trigger) { _, newValue in
                guard newValue else { return }
                trigger = false
                open()
            }
            .gampetooModal(isPresented: isPresented) {
                modalContent
            }
    }

    private func open() {
        let mode = store.nutritionEngine.getCalorieTrackingMode(username: store.currentUsername ?? "")
        step = mode == .daily ? .overview(MealSlot.dailyModeSlot) : .pickMeal
    }

    private func close() { step = nil }

    @ViewBuilder
    private var modalContent: some View {
        switch step {
        case .pickMeal:
            MealPickerContent(options: SeedDataLoader.shared.mealSlots, onPick: { step = .overview($0) }, onClose: close)
        case .overview(let meal):
            MealOverviewContent(
                meal: meal,
                onAdd: { step = .add(meal) }, onAddAi: { step = .ai(meal) }, onAddManual: { step = .manual(meal) },
                onClose: close)
                .id(meal.id)
        case .add(let meal):
            AddMealEntryContent(meal: meal, dateISO: dateISO, onClose: close)
                .id("add-\(meal.id)")
        case .ai(let meal):
            AiMealEntryContent(meal: meal, dateISO: dateISO, onClose: close)
                .id("ai-\(meal.id)")
        case .manual(let meal):
            ManualMacroEntryContent(meal: meal, onAdd: { entry in
                store.nutritionEngine.addLoggedFood(entry, mealId: meal.id, dateISO: dateISO, username: store.currentUsername ?? "")
                GampetooHaptics.success()
                close()
            }, onClose: close)
            .id("manual-\(meal.id)")
        case nil:
            EmptyView()
        }
    }
}

extension View {
    /// Runs the quick-add food flow when `trigger` becomes true (see `QuickAddMealFlow`).
    func quickAddMealFlow(trigger: Binding<Bool>, dateISO: String = DateUtility.todayLocalISO()) -> some View {
        modifier(QuickAddMealFlow(trigger: trigger, dateISO: dateISO))
    }
}
