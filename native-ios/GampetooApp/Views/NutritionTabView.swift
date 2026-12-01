import SwiftUI
import GampetooCore

private enum NutritionSubTab: String, Hashable {
    case mealLog
    case mealPlan
}

/// Exact iOS counterpart of `DailyLogPage.tsx` (isNativeIos == true):
/// Top Liquid Glass pill bar ("وعده غذایی" / "برنامه غذایی") + 120fps swipeable pages.
public struct NutritionTabView: View {
    @Environment(GampetooStore.self) private var store

    @State private var subTab: NutritionSubTab = .mealLog
    @State private var selectedDateISO: String = DateUtility.todayLocalISO()
    @State private var addSheetMealSlot: MealSlot?

    private let tabs: [LiquidTabItem<NutritionSubTab>] = [
        LiquidTabItem(id: .mealLog, title: "وعده غذایی", systemImage: "fork.knife"),
        LiquidTabItem(id: .mealPlan, title: "برنامه غذایی", systemImage: "book.fill"),
    ]

    private var username: String { store.currentUsername ?? "" }

    public var body: some View {
        VStack(spacing: 12) {
            IosLiquidBubbleBar(
                items: tabs,
                selection: $subTab,
                height: 48,
                compactHorizontal: true
            )
            .padding(.horizontal, 20)
            .padding(.top, 10)

            TabView(selection: $subTab) {
                dailyFoodLogView
                    .tag(NutritionSubTab.mealLog)
                mealPlanView
                    .tag(NutritionSubTab.mealPlan)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
        .sheet(item: $addSheetMealSlot) { slot in
            AddFoodSheetView(mealSlot: slot, dateISO: selectedDateISO)
                .environment(store)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
    }

    // MARK: - Daily Food Log SubView

    private var dailyFoodLogView: some View {
        let selectedDate = DateUtility.isoToLocalDate(selectedDateISO) ?? Date()
        let dayLog = store.nutritionEngine.getDayLog(dateISO: selectedDateISO, username: username)
        let slots = store.nutritionEngine.visibleMealSlots(username: username, date: selectedDate, todayISO: selectedDateISO)
        let calories = Int(store.nutritionEngine.totalCalories(dateISO: selectedDateISO, username: username).rounded())
        let protein = Int(store.nutritionEngine.totalProtein(dateISO: selectedDateISO, username: username).rounded())
        let carbs = Int(store.nutritionEngine.totalCarbs(dateISO: selectedDateISO, username: username).rounded())
        let fat = Int(store.nutritionEngine.totalFat(dateISO: selectedDateISO, username: username).rounded())
        let calTarget = store.nutritionEngine.getCalorieTarget(username: username, date: selectedDate, todayISO: selectedDateISO)

        return ScrollView {
            VStack(spacing: 14) {
                weeklyDateStrip

                dailyTotalsCard(calories: calories, calTarget: calTarget, protein: protein, carbs: carbs, fat: fat)

                ForEach(slots) { slot in
                    let entries = dayLog.meals[slot.id] ?? []
                    mealSlotCard(slot: slot, entries: entries)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 132)
        }
        .refreshable {
            await store.syncNow()
        }
    }

    private var weeklyDateStrip: some View {
        let today = DateUtility.todayLocalISO()
        let days = (-5...1).map { DateUtility.addLocalDays(today, days: $0) }
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(days, id: \.self) { iso in
                    let isSelected = iso == selectedDateISO
                    Button {
                        GampetooHaptics.selection()
                        selectedDateISO = iso
                    } label: {
                        Text(iso == today ? "امروز" : DateUtility.formatShortDate(iso))
                            .font(GampetooFont.font(size: 12.5, weight: isSelected ? .bold : .medium))
                            .foregroundStyle(isSelected ? GampetooColors.avocadoYellow : Color.white.opacity(0.8))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .gampetooGlassChip(
                                cornerRadius: 14,
                                ringColor: isSelected ? GampetooColors.avocadoYellow : nil
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func dailyTotalsCard(calories: Int, calTarget: Double?, protein: Int, carbs: Int, fat: Int) -> some View {
        VStack(spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("مجموع روزانه")
                        .font(GampetooFont.font(size: 13, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.75))
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(DateUtility.toPersianDigits("\(calories)"))
                            .font(GampetooFont.font(size: 28, weight: .bold))
                            .foregroundStyle(.white)
                        if let calTarget {
                            Text("/ \(DateUtility.toPersianDigits("\(Int(calTarget.rounded()))")) kcal")
                                .font(GampetooFont.font(size: 13, weight: .medium))
                                .foregroundStyle(Color.white.opacity(0.65))
                        } else {
                            Text("کالری")
                                .font(GampetooFont.font(size: 13, weight: .medium))
                                .foregroundStyle(Color.white.opacity(0.65))
                        }
                    }
                }
                Spacer()
            }

            HStack(spacing: 10) {
                macroChip(label: "پروتئین", grams: protein, ring: protein >= 120 ? GampetooColors.proteinReached : GampetooColors.proteinNear)
                macroChip(label: "کربوهیدرات", grams: carbs, ring: nil)
                macroChip(label: "چربی", grams: fat, ring: nil)
            }
        }
        .padding(18)
        .gampetooGlassPanel(cornerRadius: 26)
    }

    private func macroChip(label: String, grams: Int, ring: Color?) -> some View {
        VStack(spacing: 4) {
            Text("\(DateUtility.toPersianDigits("\(grams)")) گرم")
                .font(GampetooFont.font(size: 15, weight: .bold))
                .foregroundStyle(.white)
            Text(label)
                .font(GampetooFont.font(size: 11.5, weight: .regular))
                .foregroundStyle(Color.white.opacity(0.72))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .gampetooGlassChip(cornerRadius: 16, ringColor: ring)
    }

    private func mealSlotCard(slot: MealSlot, entries: [LoggedFoodEntry]) -> some View {
        let mealCalories = Int(entries.reduce(0.0) { $0 + ($1.calories ?? 0) }.rounded())
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(slot.icon)
                    .font(.system(size: 20))
                Text(slot.title)
                    .font(GampetooFont.font(size: 15.5, weight: .bold))
                    .foregroundStyle(.white)
                Spacer()
                if mealCalories > 0 {
                    Text("\(DateUtility.toPersianDigits("\(mealCalories)")) kcal")
                        .font(GampetooFont.font(size: 12.5, weight: .semibold))
                        .foregroundStyle(GampetooColors.avocadoYellow)
                }
                Button {
                    GampetooHaptics.light()
                    addSheetMealSlot = slot
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(GampetooColors.avocadoYellow)
                        .frame(width: 30, height: 30)
                        .gampetooGlassChip(cornerRadius: 15)
                }
                .buttonStyle(.plain)
            }

            if !entries.isEmpty {
                VStack(spacing: 6) {
                    ForEach(entries) { entry in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.name)
                                    .font(GampetooFont.font(size: 14, weight: .medium))
                                    .foregroundStyle(.white)
                                if let amount = entry.amount, !amount.isEmpty {
                                    Text(amount)
                                        .font(GampetooFont.font(size: 11.5, weight: .regular))
                                        .foregroundStyle(Color.white.opacity(0.65))
                                }
                            }
                            Spacer()
                            if let cal = entry.calories {
                                Text("\(DateUtility.toPersianDigits("\(Int(cal.rounded()))"))")
                                    .font(GampetooFont.font(size: 13, weight: .semibold))
                                    .foregroundStyle(Color.white.opacity(0.85))
                            }
                            Button {
                                GampetooHaptics.light()
                                store.nutritionEngine.deleteLoggedFood(
                                    entryId: entry.id,
                                    mealId: slot.id,
                                    dateISO: selectedDateISO,
                                    username: username
                                )
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 12))
                                    .foregroundStyle(GampetooColors.proteinUnder.opacity(0.85))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .gampetooGlassChip(cornerRadius: 12)
                    }
                }
            }
        }
        .padding(16)
        .gampetooGlassPanel(cornerRadius: 22)
    }

    // MARK: - Prescribed Meal Plan SubView

    private var mealPlanView: some View {
        ScrollView {
            VStack(spacing: 14) {
                if let plan = store.todaysMealPlan {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("برنامه غذایی امروز")
                                .font(GampetooFont.font(size: 12.5, weight: .medium))
                                .foregroundStyle(Color.white.opacity(0.7))
                            Text(plan.title)
                                .font(GampetooFont.font(size: 22, weight: .bold))
                                .foregroundStyle(.white)
                        }
                        Spacer()
                        Text(plan.type == .workout ? "روز تمرین" : "روز استراحت")
                            .font(GampetooFont.font(size: 12.5, weight: .bold))
                            .foregroundStyle(GampetooColors.avocadoYellow)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .gampetooGlassChip(cornerRadius: 12)
                    }
                    .padding(18)
                    .gampetooGlassPanel(cornerRadius: 24)

                    let visibleMeals = plan.meals.filter { ($0.enabled ?? true) && !$0.foods.isEmpty }
                    if visibleMeals.isEmpty {
                        Text("هنوز آیتمی در برنامه غذایی امروزت ثبت نکردی.")
                            .font(GampetooFont.font(size: 14, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.75))
                            .frame(maxWidth: .infinity)
                            .padding(28)
                            .gampetooGlassPanel(cornerRadius: 24)
                    } else {
                        ForEach(visibleMeals) { section in
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text(section.icon)
                                    Text(section.title)
                                        .font(GampetooFont.font(size: 16, weight: .bold))
                                        .foregroundStyle(.white)
                                    Spacer()
                                }
                                ForEach(section.foods) { food in
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(food.name)
                                                .font(GampetooFont.font(size: 14, weight: .semibold))
                                                .foregroundStyle(.white)
                                            Text(food.amount)
                                                .font(GampetooFont.font(size: 12, weight: .regular))
                                                .foregroundStyle(Color.white.opacity(0.68))
                                        }
                                        Spacer()
                                        Button("ثبت") {
                                            GampetooHaptics.success()
                                            store.nutritionEngine.addLoggedFood(
                                                LoggedFoodEntry(
                                                    id: UUID().uuidString.lowercased(),
                                                    name: food.name,
                                                    amount: food.amount,
                                                    calories: food.calories,
                                                    protein: food.protein,
                                                    carbs: food.carbs,
                                                    fat: food.fat,
                                                    fiber: food.fiber
                                                ),
                                                mealId: section.id,
                                                dateISO: selectedDateISO,
                                                username: username
                                            )
                                        }
                                        .font(GampetooFont.font(size: 12.5, weight: .bold))
                                        .foregroundStyle(GampetooColors.avocadoYellow)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .gampetooGlassChip(cornerRadius: 12)
                                    }
                                    .padding(10)
                                    .gampetooGlassChip(cornerRadius: 14)
                                }
                            }
                            .padding(16)
                            .gampetooGlassPanel(cornerRadius: 22)
                        }
                    }

                    if !plan.freeMeal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("وعده آزاد", systemImage: "sparkles")
                                .font(GampetooFont.font(size: 15, weight: .bold))
                                .foregroundStyle(GampetooColors.avocadoYellow)
                            Text(plan.freeMeal)
                                .font(GampetooFont.font(size: 13.5, weight: .regular))
                                .foregroundStyle(Color.white.opacity(0.85))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .gampetooGlassPanel(cornerRadius: 22)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 132)
        }
    }
}

// MARK: - Add Food Sheet (Persian Catalog Search + AI parse-meal + Manual)

public struct AddFoodSheetView: View {
    @Environment(GampetooStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    public let mealSlot: MealSlot
    public let dateISO: String

    @State private var mode: Int = 0 // 0 = Search, 1 = AI, 2 = Manual
    @State private var searchQuery = ""
    @State private var aiText = ""
    @State private var aiLoading = false
    @State private var aiError: String?
    @State private var manualName = ""
    @State private var manualCalories = ""
    @State private var manualProtein = ""

    private var username: String { store.currentUsername ?? "" }

    public var body: some View {
        ZStack {
            GampetooMeshBackground()
            VStack(spacing: 14) {
                HStack {
                    Text("افزودن به \(mealSlot.title)")
                        .font(GampetooFont.font(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                    Spacer()
                    Button("بستن") { dismiss() }
                        .font(GampetooFont.font(size: 14, weight: .semibold))
                        .foregroundStyle(GampetooColors.avocadoYellow)
                }
                .padding(.horizontal, 20)
                .padding(.top, 18)

                Picker("روش", selection: $mode) {
                    Text("جستجو").tag(0)
                    Text("هوش مصنوعی ✨").tag(1)
                    Text("دستی").tag(2)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 20)

                if mode == 0 {
                    searchBody
                } else if mode == 1 {
                    aiBody
                } else {
                    manualBody
                }

                Spacer()
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .preferredColorScheme(.dark)
    }

    private var searchBody: some View {
        let results = store.nutritionEngine.searchFoods(query: searchQuery, username: username)
        return VStack(spacing: 12) {
            TextField("نام غذا (مثلاً برنج، مرغ، تخم مرغ...)", text: $searchQuery)
                .font(GampetooFont.font(size: 15, weight: .medium))
                .foregroundStyle(.white)
                .padding(14)
                .gampetooGlassChip(cornerRadius: 16)
                .padding(.horizontal, 20)

            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(results) { item in
                        let unit = item.servingUnits.first ?? ServingUnit(label: "گرم", grams: 100)
                        let macros = store.nutritionEngine.macrosForServing(item: item, unit: unit, quantity: 1)
                        Button {
                            GampetooHaptics.success()
                            store.nutritionEngine.addLoggedFood(
                                LoggedFoodEntry(
                                    id: UUID().uuidString.lowercased(),
                                    name: item.nameFa,
                                    amount: "۱ \(unit.label)",
                                    calories: Double(macros.calories),
                                    protein: Double(macros.protein),
                                    carbs: Double(macros.carbs),
                                    fat: Double(macros.fat),
                                    fiber: macros.fiber.map(Double.init),
                                    quantity: 1,
                                    unitLabel: unit.label,
                                    base: EntryBaseMacros(
                                        quantity: 1,
                                        calories: Double(macros.calories),
                                        protein: Double(macros.protein),
                                        carbs: Double(macros.carbs),
                                        fat: Double(macros.fat),
                                        fiber: macros.fiber.map(Double.init)
                                    )
                                ),
                                mealId: mealSlot.id,
                                dateISO: dateISO,
                                username: username
                            )
                            dismiss()
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.nameFa)
                                        .font(GampetooFont.font(size: 14.5, weight: .semibold))
                                        .foregroundStyle(.white)
                                    Text("۱ \(unit.label) • پروتئین \(DateUtility.toPersianDigits("\(macros.protein)"))g")
                                        .font(GampetooFont.font(size: 12, weight: .regular))
                                        .foregroundStyle(Color.white.opacity(0.68))
                                }
                                Spacer()
                                Text("\(DateUtility.toPersianDigits("\(macros.calories)")) kcal")
                                    .font(GampetooFont.font(size: 13.5, weight: .bold))
                                    .foregroundStyle(GampetooColors.avocadoYellow)
                            }
                            .padding(14)
                            .gampetooGlassPanel(cornerRadius: 18)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20)
            }
        }
    }

    private var aiBody: some View {
        VStack(spacing: 14) {
            TextEditor(text: $aiText)
                .scrollContentBackground(.hidden)
                .font(GampetooFont.font(size: 15, weight: .regular))
                .foregroundStyle(.white)
                .frame(height: 110)
                .padding(12)
                .gampetooGlassChip(cornerRadius: 18)
                .overlay(alignment: .topLeading) {
                    if aiText.isEmpty {
                        Text("مثلاً: یک بشقاب قرمه سبزی و دو کفگیر برنج")
                            .font(GampetooFont.font(size: 14, weight: .regular))
                            .foregroundStyle(Color.white.opacity(0.45))
                            .padding(18)
                            .allowsHitTesting(false)
                    }
                }

            if let aiError {
                Text(aiError)
                    .font(GampetooFont.font(size: 13, weight: .medium))
                    .foregroundStyle(GampetooColors.proteinUnder)
            }

            Button {
                Task {
                    aiLoading = true
                    aiError = nil
                    do {
                        let parsed = try await store.supabase.parseMealWithAI(text: aiText)
                        for item in parsed {
                            let factor = (item.unitGrams * item.quantity) / 100.0
                            store.nutritionEngine.addLoggedFood(
                                LoggedFoodEntry(
                                    id: UUID().uuidString.lowercased(),
                                    name: item.name,
                                    amount: "\(DateUtility.toPersianDigits(String(format: "%g", item.quantity))) \(item.unit)",
                                    calories: (item.caloriesPer100g * factor).rounded(),
                                    protein: (item.proteinPer100g * factor).rounded(),
                                    carbs: (item.carbsPer100g * factor).rounded(),
                                    fat: (item.fatPer100g * factor).rounded(),
                                    fiber: item.fiberPer100g.map { ($0 * factor).rounded() }
                                ),
                                mealId: mealSlot.id,
                                dateISO: dateISO,
                                username: username
                            )
                        }
                        GampetooHaptics.success()
                        dismiss()
                    } catch {
                        aiError = error.localizedDescription
                    }
                    aiLoading = false
                }
            } label: {
                HStack(spacing: 8) {
                    if aiLoading { ProgressView().tint(GampetooColors.avocadoYellow) }
                    Text(aiLoading ? "در حال تحلیل..." : "تحلیل و ثبت با هوش مصنوعی ✨")
                        .font(GampetooFont.font(size: 15, weight: .bold))
                        .foregroundStyle(GampetooColors.avocadoYellow)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .gampetooGlassAction(cornerRadius: 18)
            }
            .buttonStyle(.plain)
            .disabled(aiLoading || aiText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 20)
    }

    private var manualBody: some View {
        VStack(spacing: 12) {
            TextField("نام غذا", text: $manualName)
                .padding(14)
                .gampetooGlassChip(cornerRadius: 16)
            TextField("کالری (kcal)", text: $manualCalories)
                .keyboardType(.decimalPad)
                .padding(14)
                .gampetooGlassChip(cornerRadius: 16)
            TextField("پروتئین (گرم - اختیاری)", text: $manualProtein)
                .keyboardType(.decimalPad)
                .padding(14)
                .gampetooGlassChip(cornerRadius: 16)

            Button {
                guard let cal = Double(manualCalories), !manualName.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                GampetooHaptics.success()
                store.nutritionEngine.addLoggedFood(
                    LoggedFoodEntry(
                        id: UUID().uuidString.lowercased(),
                        name: manualName.trimmingCharacters(in: .whitespaces),
                        calories: cal,
                        protein: Double(manualProtein)
                    ),
                    mealId: mealSlot.id,
                    dateISO: dateISO,
                    username: username
                )
                dismiss()
            } label: {
                Text("ثبت غذا")
                    .font(GampetooFont.font(size: 15, weight: .bold))
                    .foregroundStyle(GampetooColors.avocadoYellow)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .gampetooGlassAction(cornerRadius: 18)
            }
            .buttonStyle(.plain)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
    }
}
