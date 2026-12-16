import SwiftUI
import GampetooCore

/// Port of `MealOverviewModal.tsx` — what `useQuickAddMealFlow` actually shows after a meal is picked:
/// the already-logged entries for the meal (read-only) plus the three add routes.
struct MealOverviewContent: View {
    @Environment(GampetooStore.self) private var store
    let meal: MealSlot
    let onAdd: () -> Void
    let onAddAi: () -> Void
    let onAddManual: () -> Void
    let onClose: () -> Void

    private var entries: [LoggedFoodEntry] {
        _ = store.revision
        return store.nutritionEngine.getDayLog(username: store.currentUsername ?? "").meals[meal.id] ?? []
    }

    var body: some View {
        let list = entries
        let total = list.reduce(0.0) { $0 + ($1.calories ?? 0) }
        VStack(spacing: 16) {
            QAHeading(text: meal.title)

            if list.isEmpty {
                Text("چیزی برای این وعده ثبت نشده.")
                    .font(GampetooFont.font(size: 14, weight: .regular))
                    .foregroundStyle(.white)
                    .padding(.vertical, 16)
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(list) { entry in
                            HStack(spacing: 8) {
                                (Text(entry.name)
                                    .font(GampetooFont.font(size: 14, weight: .medium))
                                    .foregroundColor(.white)
                                 + Text(entry.amount.map { "  " + DateUtility.toPersianDigits($0) } ?? "")
                                    .font(GampetooFont.font(size: 14, weight: .medium))
                                    .foregroundColor(Color.white.opacity(0.6)))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                if let c = entry.calories {
                                    Text("\(QuickAddSupport.faNumber(c)) کالری")
                                        .font(GampetooFont.font(size: 12, weight: .regular))
                                        .foregroundStyle(Color.white.opacity(0.7))
                                }
                            }
                            .padding(12)
                            .gampetooGlassChip(cornerRadius: 12)
                        }
                    }
                }
                .frame(maxHeight: 256)

                Text("مجموع: \(QuickAddSupport.faNumber(total)) کیلوکالری")
                    .font(GampetooFont.font(size: 14, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.7))
            }

            QAPrimaryButton(title: "افزودن تکی خوراکی‌ها", action: onAdd)
            QAPillButton(title: "افزودن با هوش مصنوعی", systemImage: "sparkles", action: onAddAi)
            QAPillButton(title: "ورود دستی ماکروها", systemImage: "pencil.line", action: onAddManual)
            QAGhostButton(title: "بستن", action: onClose)
        }
    }
}
