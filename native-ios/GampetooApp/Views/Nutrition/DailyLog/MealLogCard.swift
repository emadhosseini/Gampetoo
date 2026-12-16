import SwiftUI
import GampetooCore

private struct MealLogCardHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// Port of `MealLogCard.tsx`: one collapsible card per meal slot (`glass-panel glass-static overflow-hidden rounded-2xl`).
///
/// Header (`p-3.5`): tapping the icon/title area toggles the panel, the 36pt "+" calls `onAdd`.
/// The panel animates its height with the web's spring (stiffness 320, damping 32) and holds the macro capsules
/// (unless `hideTotals`) plus a list of logged foods (max 256pt, scrolls); each row opens `onEditEntry`.
/// lucide `Pencil`/`Plus` -> SF Symbols `pencil`/`plus`.
///
/// The initial open/closed state is decided once, when the card first appears (`shouldMealCardStartOpen`), so adding the
/// first food during the same visit doesn't pop the panel open. Reads storage on each render and observes `store.revision`
/// (no `version` prop).
///
/// - Parameters:
///   - meal: the slot shown.
///   - title: overrides `meal.title` in the header (daily mode).
///   - hideTotals: hides the calorie subtitle and the macro capsules (daily mode; `DailyTotalsCard` carries them).
///   - dateISO: day shown (default today).
///   - onAdd: "+" tapped.
///   - onEditEntry: a food row tapped.
public struct MealLogCard: View {
    @Environment(GampetooStore.self) private var store

    public let meal: MealSlot
    public var title: String?
    public var hideTotals: Bool = false
    public var dateISO: String = DateUtility.todayLocalISO()
    public let onAdd: (MealSlot) -> Void
    public let onEditEntry: (MealSlot, LoggedFoodEntry) -> Void

    @State private var expanded: Bool?
    @State private var measuredHeight: CGFloat?

    public init(
        meal: MealSlot,
        title: String? = nil,
        hideTotals: Bool = false,
        dateISO: String = DateUtility.todayLocalISO(),
        onAdd: @escaping (MealSlot) -> Void,
        onEditEntry: @escaping (MealSlot, LoggedFoodEntry) -> Void
    ) {
        self.meal = meal
        self.title = title
        self.hideTotals = hideTotals
        self.dateISO = dateISO
        self.onAdd = onAdd
        self.onEditEntry = onEditEntry
    }

    private static let spring = Animation.spring(response: 0.351, dampingFraction: 0.894)

    public var body: some View {
        _ = store.revision
        let username = store.currentUsername ?? ""
        let engine = store.makeDailyLogEngine()
        let entries = engine.loggedEntries(mealId: meal.id, dateISO: dateISO, username: username)
        let totals = DailyLogSupport.totals(of: entries)
        let startOpen = engine.mealCardStartsOpen(hasContent: !entries.isEmpty, username: username)
        let isOpen = expanded ?? startOpen

        return VStack(spacing: 0) {
            header(entries: entries, totalCalories: totals.calories, isOpen: isOpen)
            panel(entries: entries, totals: totals, isOpen: isOpen)
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .gampetooGlassPanel(cornerRadius: 16)
        .onAppear { if expanded == nil { expanded = startOpen } }
    }

    private func header(entries: [LoggedFoodEntry], totalCalories: Double, isOpen: Bool) -> some View {
        HStack(spacing: 12) {
            Button {
                withAnimation(Self.spring) { expanded = !isOpen }
            } label: {
                HStack(spacing: 12) {
                    Text(meal.icon).font(.system(size: 20))
                    VStack(alignment: .leading, spacing: 0) {
                        Text(title ?? meal.title)
                            .font(GampetooFont.font(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                        if !hideTotals {
                            Text(entries.isEmpty ? "چیزی ثبت نشده" : "\(QuickAddSupport.faNumber(totalCalories)) کالری ثبت‌شده")
                                .font(GampetooFont.font(size: 12, weight: .regular))
                                .foregroundStyle(Color.white.opacity(0.7))
                        }
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(.isButton)
            .accessibilityValue(isOpen ? "باز" : "بسته")

            Button { onAdd(meal) } label: {
                Image(systemName: "plus")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .gampetooGlassAction(cornerRadius: 18)
                    .contentShape(Circle())
            }
            .buttonStyle(GampetooPressScaleStyle())
            .accessibilityLabel("افزودن \(meal.title)")
        }
        .padding(14)
    }

    private func panel(entries: [LoggedFoodEntry], totals: DayMacroTotals, isOpen: Bool) -> some View {
        let height: CGFloat? = {
            if let h = measuredHeight { return isOpen ? h : 0 }
            return isOpen ? nil : 0
        }()
        return VStack(spacing: 0) {
            if !hideTotals {
                MacroTotalsGrid(totals: totals)
                    .padding(.horizontal, 14)
            }

            // What those totals are made of: each row opens the amount editor for that one food.
            if !entries.isEmpty {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 8) {
                        ForEach(entries) { entry in
                            entryRow(entry)
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: 256)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 14)
                .padding(.top, 8)
            }

            Color.clear.frame(height: 12)
        }
        .fixedSize(horizontal: false, vertical: true)
        .background(GeometryReader { geo in
            Color.clear.preference(key: MealLogCardHeightKey.self, value: geo.size.height)
        })
        .onPreferenceChange(MealLogCardHeightKey.self) { h in
            if h > 0, h != measuredHeight { measuredHeight = h }
        }
        .frame(height: height, alignment: .top)
        .clipped()
        .allowsHitTesting(isOpen)
        .accessibilityHidden(!isOpen)
    }

    private func entryRow(_ entry: LoggedFoodEntry) -> some View {
        Button { onEditEntry(meal, entry) } label: {
            HStack(spacing: 8) {
                Image(systemName: "pencil")
                    .font(.system(size: 14, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.5))

                nameText(entry)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if let calories = entry.calories {
                    Text("\(QuickAddSupport.faNumber(calories)) کالری")
                        .font(GampetooFont.font(size: 12, weight: .regular))
                        .foregroundStyle(Color.white.opacity(0.7))
                }
            }
            .padding(10)
            .gampetooGlassChip(cornerRadius: 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(GampetooPressScaleStyle())
        .accessibilityLabel("ویرایش \(entry.name)")
    }

    private func nameText(_ entry: LoggedFoodEntry) -> Text {
        let name = Text(entry.name)
            .font(GampetooFont.font(size: 14, weight: .medium))
            .foregroundColor(.white)
        guard let amount = entry.amount, !amount.isEmpty else { return name }
        // `mr-2` between name and amount, approximated with an en space.
        return name + Text("\u{2002}" + DateUtility.toPersianDigits(amount))
            .font(GampetooFont.font(size: 14, weight: .medium))
            .foregroundColor(Color.white.opacity(0.6))
    }
}
