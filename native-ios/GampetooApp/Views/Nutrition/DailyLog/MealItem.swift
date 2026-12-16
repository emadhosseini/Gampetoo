import SwiftUI
import GampetooCore

/// Port of `MealItem.tsx`: one food row of the meal plan (`glass-chip grid grid-cols-3 rounded-xl px-4 py-3`):
/// name (start) | calories (center) | amount (physical left, semibold).
///
/// - Parameters:
///   - item: the plan food.
///   - eaten: shows a green check and dims the row (50%).
///   - onSelect: when given the row is a button ("ثبت X در غذاهای خورده‌شده"); otherwise a plain row.
///
/// lucide `CheckCircle2` -> SF Symbol `checkmark.circle`.
public struct MealItem: View {
    public let item: PlanFoodItem
    public var eaten: Bool = false
    public var onSelect: ((PlanFoodItem) -> Void)?

    public init(item: PlanFoodItem, eaten: Bool = false, onSelect: ((PlanFoodItem) -> Void)? = nil) {
        self.item = item
        self.eaten = eaten
        self.onSelect = onSelect
    }

    private var row: some View {
        HStack(spacing: 0) {
            HStack(spacing: 6) {
                if eaten {
                    Image(systemName: "checkmark.circle")
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(GampetooColors.proteinReached)
                }
                Text(item.name)
                    .font(GampetooFont.font(size: 14, weight: .regular))
                    .foregroundStyle(.white)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(item.calories.map { "\(QuickAddSupport.faNumber($0)) کیلوکالری" } ?? "")
                .font(GampetooFont.font(size: 14, weight: .regular))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .center)

            Text(DateUtility.toPersianDigits(item.amount))
                .font(GampetooFont.font(size: 14, weight: .bold))
                .foregroundStyle(.white)
                // `text-left` is physical: the right-to-left row ends on the physical left.
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .gampetooGlassChip(cornerRadius: 12)
        .opacity(eaten ? 0.5 : 1)
    }

    public var body: some View {
        if let onSelect {
            Button { onSelect(item) } label: { row.contentShape(Rectangle()) }
                .buttonStyle(GampetooPressScaleStyle())
                .accessibilityLabel("ثبت \(item.name) در غذاهای خورده‌شده")
        } else {
            row
        }
    }
}
