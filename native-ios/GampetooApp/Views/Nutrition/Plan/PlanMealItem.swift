import SwiftUI
import GampetooCore

/// Port of `MealItem.tsx` (private `Plan` variant for the meal-plan tab).
///
/// `glass-chip grid grid-cols-3 rounded-xl px-4 py-3` with name (start), calories (centre, "N کیلوکالری")
/// and amount (physical left, semibold), all `text-sm text-white`. When `eaten`: a green-400 checkmark
/// (lucide CheckCircle2 -> SF `checkmark.circle`) before the name and the row dims to 50%.
/// With `onSelect` the row is a button (press scale 0.965, the iOS `.glass-chip:active`).
public struct PlanMealItem: View {
    public let item: PlanFoodItem
    public var eaten: Bool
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
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(PlanColors.green400)
                        .frame(width: 16, height: 16)
                }
                Text(item.name)
                    .font(GampetooFont.font(size: 14, weight: .regular))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(item.calories.map { "\(QuickAddSupport.faNumber($0)) کیلوکالری" } ?? "")
                .font(GampetooFont.font(size: 14, weight: .regular))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, alignment: .center)

            Text(DateUtility.toPersianDigits(item.amount))
                .font(GampetooFont.font(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .gampetooGlassChip(cornerRadius: 12)
        .opacity(eaten ? 0.5 : 1)
    }

    public var body: some View {
        if let onSelect {
            Button { onSelect(item) } label: { row.contentShape(Rectangle()) }
                .buttonStyle(GampetooPressScaleStyle(scale: 0.965))
                .accessibilityLabel("ثبت \(item.name) در غذاهای خورده‌شده")
        } else {
            row
        }
    }
}

/// Tailwind palette values used by the plan tab.
enum PlanColors {
    static let green400 = Color(red: 74 / 255, green: 222 / 255, blue: 128 / 255)
    static let green500 = Color(red: 34 / 255, green: 197 / 255, blue: 94 / 255)
    static let amber300 = Color(red: 252 / 255, green: 211 / 255, blue: 77 / 255)
    static let amber500 = Color(red: 245 / 255, green: 158 / 255, blue: 11 / 255)
    static let amber700 = Color(red: 180 / 255, green: 83 / 255, blue: 9 / 255)
    static let zinc200 = Color(red: 228 / 255, green: 228 / 255, blue: 231 / 255)
}

/// Shared collapsible card header of `MealCard` / `SubstitutionsCard`:
/// `grid-cols-[24px_1fr_24px]` — empty cell, centred emoji (text-lg) + title (text-sm bold), chevron (16pt,
/// zinc-200, rotates 180deg over 150ms) at the end.
struct PlanCollapsibleHeader: View {
    let icon: String
    let title: String
    let isOpen: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 0) {
                Color.clear.frame(width: 24, height: 1)
                HStack(spacing: 8) {
                    Text(icon).font(.system(size: 18)).frame(height: 28)
                    Text(title)
                        .font(GampetooFont.font(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                }
                .frame(maxWidth: .infinity)
                Image(systemName: "chevron.down")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(PlanColors.zinc200)
                    .frame(width: 16, height: 16)
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
                    .animation(.easeInOut(duration: 0.15), value: isOpen)
                    .frame(width: 24, alignment: .trailing)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
