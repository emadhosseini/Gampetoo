import SwiftUI
import GampetooCore

/// The food + meal a tap on a plan row selected (web `picked` state of NutritionPage).
public struct PlanFoodPick: Identifiable, Equatable {
    public let meal: MealSection
    public let food: PlanFoodItem
    public var id: String { meal.id + "/" + food.id }
    public init(meal: MealSection, food: PlanFoodItem) { self.meal = meal; self.food = food }
}

/// Port of `LogPlanFoodModal.tsx` — card CONTENT only; present it inside `GampetooModalOverlay`
/// (`MealPlanTabContent` does). Confirm/adjust the amount of a planned food, then it is written straight
/// into today's eaten-food log (slot via `resolveLogSlotId`).
///
/// Macro source, best first: catalog+unit ("serving", unit menu enabled) -> the plan's own macros (or the
/// seed plan's) scaled linearly -> catalog composition from calories -> calories only (amber warning).
public struct LogPlanFoodModalContent: View {
    @Environment(GampetooStore.self) private var store
    public let pick: PlanFoodPick
    /// Fired after the entry is written, with the food name (drives the green confirmation banner).
    public let onLogged: (String) -> Void
    public let onClose: () -> Void

    @State private var value = ""
    @State private var unit: ServingUnit?
    @State private var catalogFood: CatalogFoodItem?
    @State private var loaded = false
    @FocusState private var focused: Bool

    public init(pick: PlanFoodPick, onLogged: @escaping (String) -> Void, onClose: @escaping () -> Void) {
        self.pick = pick
        self.onLogged = onLogged
        self.onClose = onClose
    }

    private var username: String { store.currentUsername ?? "" }
    private var planned: (quantity: Double, unitLabel: String) { PlanFoodLogging.parseAmount(pick.food.amount) }
    private var parsedQuantity: Double? { QuickAddSupport.parseLocalizedNumber(value) }
    private var valid: Bool { (parsedQuantity ?? 0) > 0 }

    private var quote: PlanFoodLogging.Quote {
        let engine = store.nutritionEngine
        let fromPlan = PlanFoodLogging.planMacros(pick.food)
            ?? engine.findSeedFoodMacros(id: pick.food.id, calories: pick.food.calories ?? 0)
        return PlanFoodLogging.quote(
            food: pick.food, planned: planned, effectiveQuantity: valid ? (parsedQuantity ?? 0) : planned.quantity,
            catalogFood: catalogFood, unit: unit, fromPlan: fromPlan,
            macrosForServing: { engine.macrosForServing(item: $0, unit: $1, quantity: $2) })
    }

    public var body: some View {
        let q = quote
        return VStack(spacing: 16) {
            QAHeading(text: pick.food.name)

            Text("ثبت در «\(pick.meal.title)» — مقدار رو در صورت نیاز تغییر بده")
                .font(GampetooFont.font(size: 14, weight: .regular))
                .foregroundStyle(Color.white.opacity(0.6))
                .multilineTextAlignment(.center)

            HStack(spacing: 8) {
                TextField("", text: $value)
                    .font(GampetooFont.font(size: 14, weight: .regular))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .keyboardType(.decimalPad)
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit { qaDismissKeyboard() }
                    .frame(width: 80 - 16)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 8)
                    .gampetooGlassChip(cornerRadius: 8)
                    .accessibilityLabel("مقدار")

                if let catalogFood, unit != nil {
                    unitMenu(catalogFood)
                } else {
                    Text(q.unitLabel)
                        .font(GampetooFont.font(size: 14, weight: .regular))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(12)
            .gampetooGlassChip(cornerRadius: 12)

            Text(PlanFoodLogging.summaryLine(q.macros))
                .font(GampetooFont.font(size: 14, weight: .regular))
                .foregroundStyle(Color.white.opacity(0.7))
                .multilineTextAlignment(.center)

            if q.source == .calories {
                Text("ارزش غذایی این مورد ثبت نشده — فقط کالریش به آمار روز اضافه می‌شه.")
                    .font(GampetooFont.font(size: 12, weight: .regular))
                    .foregroundStyle(PlanColors.amber300)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(PlanColors.amber500.opacity(0.10)))
            }

            QAPrimaryButton(title: "ثبت در غذاهای خورده‌شده", disabled: !valid, action: handleLog)
            QAGhostButton(title: "بستن", action: onClose)
        }
        .onAppear(perform: load)
    }

    private func unitMenu(_ food: CatalogFoodItem) -> some View {
        Menu {
            ForEach(food.servingUnits, id: \.label) { u in
                Button(u.label) { unit = u }
            }
        } label: {
            HStack {
                Text(unit?.label ?? "")
                    .font(GampetooFont.font(size: 14, weight: .regular))
                    .foregroundStyle(.white)
                Spacer()
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.white.opacity(0.6))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .gampetooGlassChip(cornerRadius: 8)
        }
        .accessibilityLabel("واحد")
    }

    /// Mirrors the web `useEffect([food])`: seed the text field and (when the catalog knows the plan's unit) the unit.
    private func load() {
        guard !loaded else { return }
        loaded = true
        let parsed = planned
        let entry = store.nutritionEngine.findCatalogFood(id: pick.food.id, name: pick.food.name, username: username)
        catalogFood = entry
        unit = entry?.servingUnits.first { $0.label == parsed.unitLabel }
        value = parsed.quantity == parsed.quantity.rounded() && abs(parsed.quantity) < 1e15
            ? String(Int(parsed.quantity)) : String(parsed.quantity)
    }

    private func handleLog() {
        guard valid, let quantity = parsedQuantity else { return }
        qaDismissKeyboard()
        let q = quote
        store.nutritionEngine.logPlanFood(
            pick.food, mealId: pick.meal.id, quantity: quantity, unitLabel: q.unitLabel, macros: q.macros,
            username: username)
        onLogged(pick.food.name)
        onClose()
    }
}
