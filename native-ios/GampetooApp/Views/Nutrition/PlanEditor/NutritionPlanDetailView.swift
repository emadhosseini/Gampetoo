import SwiftUI
import GampetooCore

/// Port of `NutritionPlanDetailPage` (`/settings/nutrition/:type`): edit one of the two meal plans —
/// per-meal toggle, food search/toggle/quantity/unit, "نوشتن برنامه با متن" import, total calories, save.
/// Page content only (`space-y-6 px-5 pb-5 pt-10`); the caller embeds it in the settings navigation.
/// Requires `GampetooStore` in the environment. Writes to the active program (`emad-programs`).
public struct NutritionPlanDetailView: View {
    @Environment(GampetooStore.self) private var store

    private let type: MealPlanType?
    private let onBack: () -> Void
    private let startWithImport: Bool

    /// - Parameter typeId: route param, `"workout"` or `"rest"`; anything else shows "برنامه غذایی پیدا نشد.".
    public init(typeId: String, startWithImport: Bool = false, onBack: @escaping () -> Void) {
        self.type = MealPlanType(rawValue: typeId)
        self.startWithImport = startWithImport
        self.onBack = onBack
    }

    /// - Parameter startWithImport: open the "نوشتن برنامه با متن" modal immediately (the plan tab's import button).
    public init(type: MealPlanType, startWithImport: Bool = false, onBack: @escaping () -> Void) {
        self.type = type
        self.startWithImport = startWithImport
        self.onBack = onBack
    }

    @State private var plan: MealPlan?
    @State private var openMealId: String?
    @State private var saved = false
    @State private var importOpen = false
    @State private var mealQueries: [String: String] = [:]
    @State private var searchActive: [String: Bool] = [:]
    @State private var regularFoods: [CatalogFoodItem] = []
    @State private var supplementFoods: [CatalogFoodItem] = []

    private var username: String { store.currentUsername ?? "" }
    private var slots: [MealSlot] { SeedDataLoader.shared.mealSlots }
    private var pool: [CatalogFoodItem] { regularFoods + supplementFoods }

    private var title: String {
        type == .rest ? "برنامه غذایی روزهای استراحت" : "برنامه غذایی روزهای تمرین"
    }

    public var body: some View {
        Group {
            if type == nil {
                Text("برنامه غذایی پیدا نشد.")
                    .font(GampetooFont.font(size: 16, weight: .regular))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
            } else if let plan {
                content(plan)
            } else {
                Color.clear
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .onAppear(perform: load)
        .gampetooModal(isPresented: $importOpen) {
            if let type {
                PlanTextImportSheet(
                    planType: type,
                    onClose: { importOpen = false },
                    onApplied: {
                        // Written straight to storage — rebuild the draft so ذخیره can't restore the old plan.
                        plan = buildInitialPlan(type)
                        saved = true
                    })
            }
        }
    }

    // MARK: Data

    private func load() {
        guard let type, plan == nil else { return }
        regularFoods = store.nutritionEngine.quickAddRegularFoods(username: username)
        supplementFoods = store.nutritionEngine.quickAddSupplementFoods()
        plan = buildInitialPlan(type)
        if startWithImport { importOpen = true }
    }

    private func buildInitialPlan(_ type: MealPlanType) -> MealPlan {
        let program = store.programEngine.getActiveProgram(username: username)
        let existing = type == .workout ? program.nutrition.workout : program.nutrition.rest
        return PlanEditing.buildInitialPlan(existing: existing, slots: slots)
    }

    private func mutate(_ edit: (MealPlan) -> MealPlan) {
        saved = false
        if let current = plan { plan = edit(current) }
    }

    private func handleSave() {
        guard let plan, let type else { return }
        var program = store.programEngine.getActiveProgram(username: username)
        if type == .workout { program.nutrition.workout = plan } else { program.nutrition.rest = plan }
        store.programEngine.updateProgram(program, username: username, trackAsUserEdit: true)
        saved = true
    }

    // MARK: Content

    private func content(_ plan: MealPlan) -> some View {
        ScrollView {
            VStack(spacing: 24) {
                PlanPageHeader(title: title, titleSize: 20, titleHorizontalPadding: 44, onBack: onBack)

                // "glass-tap flex w-full items-center justify-center gap-2 rounded-2xl py-3 font-semibold" — no fill.
                Button { importOpen = true } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "doc.text").font(.system(size: 17, weight: .regular))
                        Text("نوشتن برنامه با متن").font(GampetooFont.font(size: 16, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(GampetooPressScaleStyle())

                PlanSaveButton(saved: saved, action: handleSave)

                VStack(spacing: 12) {
                    ForEach(plan.meals) { meal in
                        mealCard(meal)
                    }
                }

                VStack(spacing: 4) {
                    Text("مجموع کالری روز")
                        .font(GampetooFont.font(size: 14, weight: .regular))
                        .foregroundStyle(.white)
                    Text("\(QuickAddSupport.faNumber(PlanEditing.totalCalories(plan))) کیلوکالری")
                        .font(GampetooFont.font(size: 20, weight: .bold))
                        .foregroundStyle(.white)
                }
                .multilineTextAlignment(.center)
                .padding(16)
                .frame(maxWidth: .infinity)
                .gampetooGlassPanel(cornerRadius: 16)

                PlanSaveButton(saved: saved, action: handleSave)
            }
            .padding(.horizontal, 20)
            .padding(.top, 40)
            .padding(.bottom, 20)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
    }

    private func mealCard(_ meal: MealSection) -> some View {
        let isOpen = openMealId == meal.id
        let enabled = meal.enabled ?? true
        let calories = PlanEditing.mealCalories(meal)
        let toggleOpen = { openMealId = isOpen ? nil : meal.id }

        return VStack(spacing: 0) {
            // grid-cols-[44px_1fr_auto_24px] gap-2
            HStack(spacing: 8) {
                GampetooLimeToggle(isOn: enabled) {
                    mutate { PlanEditing.toggleMealEnabled($0, mealId: meal.id) }
                }

                Button(action: toggleOpen) {
                    HStack(spacing: 8) {
                        Text(meal.icon).font(.system(size: 20))
                        Text(meal.title)
                            .font(GampetooFont.font(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if calories > 0 {
                    Text("\(QuickAddSupport.faNumber(calories)) کیلوکالری")
                        .font(GampetooFont.font(size: 14, weight: .medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .fixedSize()
                } else {
                    Color.clear.frame(width: 0, height: 1)
                }

                Button(action: toggleOpen) {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(PlanEditorColors.zinc200)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                        .animation(.easeInOut(duration: 0.15), value: isOpen)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isOpen ? "بستن" : "باز کردن")
            }

            if isOpen {
                PlanMealFoodList(
                    meal: meal,
                    query: Binding(
                        get: { mealQueries[meal.id] ?? "" },
                        set: { value in
                            mealQueries[meal.id] = value
                            if value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { searchActive[meal.id] = false }
                        }),
                    searchActive: Binding(get: { searchActive[meal.id] ?? false }, set: { searchActive[meal.id] = $0 }),
                    regularFoods: regularFoods,
                    pool: pool,
                    onToggleFood: { entry in mutate { PlanEditing.toggleFood($0, mealId: meal.id, entry: entry) } },
                    onUpdateQuantity: { entry, quantity, unit in
                        mutate { PlanEditing.updateFoodQuantity($0, mealId: meal.id, entry: entry, quantity: quantity, unit: unit) }
                    })
                    .padding(.top, 16)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .gampetooGlassPanel(cornerRadius: 16)
    }
}

/// Port of `MealFoodList`: search box, bounded scrollable list (`max-h-76`), selected foods floated to the top.
private struct PlanMealFoodList: View {
    @Environment(GampetooStore.self) private var store

    let meal: MealSection
    @Binding var query: String
    @Binding var searchActive: Bool
    let regularFoods: [CatalogFoodItem]
    let pool: [CatalogFoodItem]
    let onToggleFood: (CatalogFoodItem) -> Void
    let onUpdateQuantity: (CatalogFoodItem, Double, ServingUnit) -> Void

    @State private var suggested: [CatalogFoodItem]?

    private var username: String { store.currentUsername ?? "" }

    private var isFiltering: Bool {
        searchActive || query.trimmingCharacters(in: .whitespacesAndNewlines).count > QuickAddSupport.autoSearchMinLength
    }

    private var baseFoods: [CatalogFoodItem] {
        if isFiltering { return store.nutritionEngine.quickAddSearch(query: query, mealId: meal.id, username: username) }
        return suggested ?? store.nutritionEngine.suggestedFoods(mealId: meal.id, username: username)
    }

    var body: some View {
        let foods = PlanEditing.visibleFoods(meal: meal, base: baseFoods, pool: pool)

        VStack(spacing: 8) {
            searchBar

            if isFiltering && foods.isEmpty {
                Text("غذایی پیدا نشد.")
                    .font(GampetooFont.font(size: 14, weight: .regular))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }

            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(foods) { entry in
                        PlanFoodRow(
                            entry: entry,
                            selected: meal.foods.first(where: { $0.id == entry.id }),
                            onToggle: { onToggleFood(entry) },
                            onUpdate: { quantity, unit in onUpdateQuantity(entry, quantity, unit) })
                    }
                }
                .padding(.trailing, 4) // `pl-1` (physical left)
            }
            .frame(maxHeight: 304)
        }
        .onAppear {
            if suggested == nil { suggested = store.nutritionEngine.suggestedFoods(mealId: meal.id, username: username) }
        }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            TextField("", text: $query, prompt: Text("جستجوی غذا...").foregroundColor(Color.white.opacity(0.5)))
                .font(GampetooFont.font(size: 14, weight: .regular))
                .foregroundStyle(.white)
                .submitLabel(.search)
                .onSubmit(submit)
                .padding(.horizontal, 8)
                .padding(.vertical, 8)

            if !query.isEmpty {
                Button {
                    query = ""
                    searchActive = false
                } label: {
                    Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.white.opacity(0.6))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("پاک کردن")
            }

            Button(action: submit) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .gampetooGlassAction(cornerRadius: 8)
            }
            .buttonStyle(GampetooPressScaleStyle())
            .accessibilityLabel("جستجو")
        }
        .padding(8)
        .gampetooGlassChip(cornerRadius: 12)
    }

    private func submit() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        searchActive = true
    }
}

/// One food row: `glass-chip flex flex-wrap items-center gap-3 rounded-xl p-3`.
private struct PlanFoodRow: View {
    let entry: CatalogFoodItem
    let selected: PlanFoodItem?
    let onToggle: () -> Void
    let onUpdate: (Double, ServingUnit) -> Void

    private var parsed: (quantity: Double, unitLabel: String)? { selected.map { PlanEditing.parseAmount($0.amount) } }
    private var selectedUnit: ServingUnit? {
        guard let parsed else { return entry.servingUnits.first }
        return entry.servingUnits.first(where: { $0.label == parsed.unitLabel }) ?? entry.servingUnits.first
    }
    private var quantity: Double { parsed?.quantity ?? 1 }

    private var nameText: some View {
        Text(entry.nameFa)
            .font(GampetooFont.font(size: 14, weight: .semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var caloriesText: some View {
        Group {
            if let calories = selected?.calories {
                Text("\(QuickAddSupport.faNumber(calories)) کیلوکالری")
                    .font(GampetooFont.font(size: 14, weight: .regular))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
    }

    private var quantityGroup: some View {
        HStack(spacing: 8) {
            if let unit = selectedUnit {
                PlanDecimalField(value: quantity) { next in onUpdate(next, unit) }

                PlanMenuChip(
                    items: entry.servingUnits.map { (value: $0.label, title: $0.label) },
                    selection: unit.label, placeholder: unit.label
                ) { label in
                    let chosen = entry.servingUnits.first(where: { $0.label == label }) ?? entry.servingUnits[0]
                    onUpdate(quantity, chosen)
                }
            }
        }
    }

    var body: some View {
        Group {
            if selected != nil {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        GampetooLimeToggle(isOn: true, onChange: onToggle)
                        nameText
                        caloriesText
                        quantityGroup
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 12) {
                            GampetooLimeToggle(isOn: true, onChange: onToggle)
                            nameText
                            caloriesText
                        }
                        quantityGroup
                    }
                }
            } else {
                HStack(spacing: 12) {
                    GampetooLimeToggle(isOn: false, onChange: onToggle)
                    nameText
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .gampetooGlassChip(cornerRadius: 12)
    }
}
