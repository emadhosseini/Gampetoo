import SwiftUI
import GampetooCore

/// Port of `MealAddChoiceModal.tsx` — the three-way fork (single foods / AI / manual macros).
/// Also the body of `MealOverviewModal` minus the logged list (see `MealOverviewModalContent`).
struct MealAddChoiceContent: View {
    let meal: MealSlot
    let onAdd: () -> Void
    let onAddAi: () -> Void
    let onAddManual: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            QAHeading(text: "افزودن به وعده \(meal.title)")
            choices
            QAGhostButton(title: "بستن", action: onClose)
        }
    }

    @ViewBuilder var choices: some View {
        QAPrimaryButton(title: "افزودن تکی خوراکی‌ها", action: onAdd)
        QAPillButton(title: "افزودن با هوش مصنوعی", systemImage: "sparkles", action: onAddAi)
        QAPillButton(title: "ورود دستی ماکروها", systemImage: "pencil.line", action: onAddManual)
    }
}
