import SwiftUI
import GampetooCore

/// Body of `MealDisplaySettingsModal.tsx` (put it inside `.gampetooModal`): which meals show up at all, whether
/// workout meals hide on rest days, and whether meal cards start auto/open/closed. Display-only: nothing logged is deleted.
///
/// - Parameters:
///   - slots: every meal slot (`DailyLogEngine.allMealSlots`).
///   - initial: current settings (`DailyLogEngine.appSettings`).
///   - onSave: receives (hiddenMealIds, mealCardDefault, hideWorkoutMealsOnRestDays); the caller persists
///     (`DailyLogEngine.saveMealDisplaySettings`) and closes.
///   - onClose: "بستن".
public struct MealDisplaySettingsContent: View {
    public let slots: [MealSlot]
    public let onSave: (_ hiddenMealIds: [String], _ cardDefault: MealCardDefault, _ hideWorkoutMealsOnRestDays: Bool) -> Void
    public let onClose: () -> Void

    @State private var hidden: [String]
    @State private var cardDefault: MealCardDefault
    @State private var autoWorkoutMeals: Bool

    public init(
        slots: [MealSlot],
        initial: AppSettings,
        onSave: @escaping (_ hiddenMealIds: [String], _ cardDefault: MealCardDefault, _ hideWorkoutMealsOnRestDays: Bool) -> Void,
        onClose: @escaping () -> Void
    ) {
        self.slots = slots
        self.onSave = onSave
        self.onClose = onClose
        _hidden = State(initialValue: initial.hiddenMealIds)
        _cardDefault = State(initialValue: initial.mealCardDefault)
        _autoWorkoutMeals = State(initialValue: initial.hideWorkoutMealsOnRestDays)
    }

    private static let labels: [MealCardDefault: String] = [.auto: "خودکار", .expanded: "باز", .collapsed: "بسته"]
    private static let hints: [MealCardDefault: String] = [
        .auto: "وعده‌ای که چیزی توش ثبت شده باز باشه", .expanded: "همه باز", .collapsed: "همه بسته",
    ]
    private static let options: [MealCardDefault] = [.auto, .expanded, .collapsed]

    private func toggleMeal(_ id: String) {
        if hidden.contains(id) { hidden.removeAll { $0 == id } } else { hidden.append(id) }
    }

    public var body: some View {
        let visibleCount = slots.count - hidden.count

        VStack(spacing: 16) {
            Text("نمایش وعده‌های غذایی")
                .font(GampetooFont.font(size: 18, weight: .bold))
                .foregroundStyle(.white)

            Text("وعده‌ای که خاموش کنی فقط از صفحه‌ها برداشته می‌شه — چیزی که توش ثبت یا برنامه‌ریزی کردی پاک نمی‌شه.")
                .font(GampetooFont.font(size: 12, weight: .regular))
                .foregroundStyle(Color.white.opacity(0.5))
                .lineSpacing(4)
                .multilineTextAlignment(.center)

            VStack(spacing: 8) {
                ForEach(slots) { slot in
                    HStack(spacing: 12) {
                        GampetooLimeToggle(isOn: !hidden.contains(slot.id)) { toggleMeal(slot.id) }
                        Text(slot.icon).font(.system(size: 18))
                        Text(slot.title)
                            .font(GampetooFont.font(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(12)
                    .gampetooGlassChip(cornerRadius: 12)
                }
            }

            // Turning every meal off is said out loud rather than blocked.
            if visibleCount <= 0 {
                Text("همه‌ی وعده‌ها خاموشن — صفحه‌ی وعده‌ها خالی نشون داده می‌شه.")
                    .font(GampetooFont.font(size: 12, weight: .regular))
                    .foregroundStyle(Color(red: 252 / 255, green: 211 / 255, blue: 77 / 255))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(12)
                    .background(Color(red: 245 / 255, green: 158 / 255, blue: 11 / 255).opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            HStack(alignment: .top, spacing: 12) {
                GampetooLimeToggle(isOn: autoWorkoutMeals) { autoWorkoutMeals.toggle() }
                VStack(alignment: .leading, spacing: 2) {
                    Text("وعده‌های تمرینی فقط روزهای تمرین")
                        .font(GampetooFont.font(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                    Text("«قبل تمرین» و «بعد تمرین» توی روزهای استراحت خودکار پنهان می‌شن و روز تمرین برمی‌گردن.")
                        .font(GampetooFont.font(size: 11, weight: .regular))
                        .foregroundStyle(Color.white.opacity(0.5))
                        .lineSpacing(5)
                        .multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .gampetooGlassChip(cornerRadius: 12)

            VStack(spacing: 8) {
                Text("کارت وعده‌ها اولش")
                    .font(GampetooFont.font(size: 14, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.6))
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 8) {
                    ForEach(Self.options, id: \.self) { option in
                        Button { cardDefault = option } label: {
                            VStack(spacing: 2) {
                                Text(Self.labels[option] ?? "")
                                    .font(GampetooFont.font(size: 14, weight: .bold))
                                    .foregroundStyle(.white)
                                Text(Self.hints[option] ?? "")
                                    .font(GampetooFont.font(size: 10, weight: .regular))
                                    .foregroundStyle(Color.white.opacity(0.5))
                                    .lineSpacing(4)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 12)
                            .background { optionBackground(selected: cardDefault == option) }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            QAPrimaryButton(title: "ذخیره") { onSave(hidden, cardDefault, autoWorkoutMeals) }
            QAGhostButton(title: "بستن", action: onClose)
        }
    }

    /// `.glass-selected` (white 22% + 1.5pt white 55% ring) vs `.glass-chip`.
    @ViewBuilder
    private func optionBackground(selected: Bool) -> some View {
        if selected {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.22))
                RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.55), lineWidth: 1.5)
            }
        } else {
            Color.clear.gampetooGlassChip(cornerRadius: 12)
        }
    }
}
