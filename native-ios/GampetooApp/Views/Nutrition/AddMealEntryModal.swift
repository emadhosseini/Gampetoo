import SwiftUI
import GampetooCore

/// Port of `AddMealEntryModal.tsx`: food search -> pick -> quantity/unit (or macro-target mode) -> log.
struct AddMealEntryContent: View {
    @Environment(GampetooStore.self) private var store

    let meal: MealSlot
    var dateISO: String = DateUtility.todayLocalISO()
    let onClose: () -> Void

    @State private var query = ""
    @State private var searchActive = false
    @State private var selected: CatalogFoodItem?
    @State private var unit: ServingUnit?
    @State private var quantityText = "1"
    @State private var macroMode = false
    @State private var macroKey: QuickAddSupport.ReversibleMacro = .calories
    @State private var macroValueText = "0"
    @State private var justAdded: String?
    @State private var justAddedToken = 0
    @FocusState private var focus: Field?
    private enum Field { case search, quantity, macro }

    private var username: String { store.currentUsername ?? "" }
    private var engine: NutritionEngine { store.nutritionEngine }

    private var isFiltering: Bool {
        searchActive || query.trimmingCharacters(in: .whitespacesAndNewlines).count > QuickAddSupport.autoSearchMinLength
    }

    private var visibleFoods: [CatalogFoodItem] {
        isFiltering
            ? engine.quickAddSearch(query: query, mealId: meal.id, username: username)
            : engine.suggestedFoods(mealId: meal.id, username: username)
    }

    private var quantity: Double { QuickAddSupport.parseLocalizedNumber(quantityText) ?? 0 }
    private var macroValue: Double { QuickAddSupport.parseLocalizedNumber(macroValueText) ?? 0 }

    private var effectiveQuantity: Double {
        guard macroMode else { return quantity }
        guard let selected, let unit else { return 0 }
        return QuickAddSupport.quantityForMacroTarget(selected, macroKey, target: macroValue, unit: unit)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                header

                if let justAdded {
                    Text("«\(justAdded)» اضافه شد ✅")
                        .font(GampetooFont.font(size: 14, weight: .semibold))
                        .foregroundStyle(Color(red: 74/255, green: 222/255, blue: 128/255))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(Color(red: 34/255, green: 197/255, blue: 94/255).opacity(0.15), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                searchBar
                foodList

                if let selected, let unit {
                    if macroMode { macroPanel(selected, unit) } else { quantityPanel(selected, unit) }
                }

                QAPrimaryButton(title: "افزودن", disabled: selected == nil || effectiveQuantity <= 0, action: handleAdd)
                QAGhostButton(title: "بستن", action: onClose)
            }
        }
        .frame(maxHeight: UIScreen.main.bounds.height * 0.85 - 100)
        .scrollDismissesKeyboard(.interactively)
        .animation(.easeOut(duration: 0.15), value: justAdded)
    }

    // MARK: Header (calculator toggle at the physical left, title centred)

    private var header: some View {
        ZStack(alignment: .trailing) {
            Text("افزودن به وعده \(meal.title)")
                .font(GampetooFont.font(size: 18, weight: .bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 44)

            Button(action: toggleMacroMode) {
                Image(systemName: "plus.forwardslash.minus")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(macroMode ? GampetooColors.avocadoLime : .white)
                    .frame(width: 36, height: 36)
                    .background {
                        if macroMode {
                            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.22))
                            RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.white.opacity(0.55), lineWidth: 1.5)
                        } else {
                            Color.clear.gampetooGlassChip(cornerRadius: 8)
                        }
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("ورود مقدار بر اساس ماکرو")
        }
    }

    // MARK: Search

    private var searchBar: some View {
        HStack(spacing: 8) {
            TextField("", text: $query, prompt: Text("جستجوی غذا...").foregroundColor(Color.white.opacity(0.5)))
                .font(GampetooFont.font(size: 14, weight: .regular))
                .foregroundStyle(.white)
                .focused($focus, equals: .search)
                .submitLabel(.search)
                .onSubmit(submitSearch)
                .onChange(of: query) { _, v in
                    if v.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { searchActive = false }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 8)

            if !query.isEmpty {
                Button {
                    query = ""; searchActive = false
                } label: {
                    Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.white.opacity(0.6))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("پاک کردن")
            }

            Button(action: submitSearch) {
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

    private func submitSearch() {
        qaDismissKeyboard()
        searchActive = true
    }

    private var foodList: some View {
        let foods = visibleFoods
        return ScrollView {
            VStack(spacing: 8) {
                if isFiltering && foods.isEmpty {
                    Text("غذایی پیدا نشد.")
                        .font(GampetooFont.font(size: 14, weight: .regular))
                        .foregroundStyle(.white)
                        .padding(.vertical, 8)
                }
                ForEach(foods) { entry in
                    let isSel = selected?.id == entry.id
                    Button { selectFood(entry) } label: {
                        Text(entry.nameFa)
                            .font(GampetooFont.font(size: 14, weight: .medium))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .gampetooGlassChip(cornerRadius: 12)
                            .overlay {
                                if isSel {
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(GampetooColors.avocadoYellow.opacity(0.12))
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(GampetooColors.avocadoYellow.opacity(0.9), lineWidth: 1.5)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(maxHeight: 200)
    }

    // MARK: Quantity / macro panels

    private func unitMenu(_ food: CatalogFoodItem, _ unit: ServingUnit) -> some View {
        Menu {
            ForEach(food.servingUnits, id: \.label) { u in
                Button(u.label) { self.unit = u }
            }
        } label: {
            HStack {
                Text(unit.label)
                    .font(GampetooFont.font(size: 14, weight: .regular))
                    .foregroundStyle(.white)
                Spacer()
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 11)).foregroundStyle(Color.white.opacity(0.6))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .gampetooGlassChip(cornerRadius: 8)
        }
    }

    private func numberField(_ text: Binding<String>, width: CGFloat, field: Field, label: String) -> some View {
        TextField("", text: text)
            .font(GampetooFont.font(size: 14, weight: .regular))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .keyboardType(.decimalPad)
            .focused($focus, equals: field)
            .submitLabel(.done)
            .onSubmit { qaDismissKeyboard() }
            .frame(width: width)
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
            .gampetooGlassChip(cornerRadius: 8)
            .accessibilityLabel(label)
    }

    private func quantityPanel(_ food: CatalogFoodItem, _ unit: ServingUnit) -> some View {
        let m = engine.macrosForServing(item: food, unit: unit, quantity: quantity)
        return VStack(spacing: 12) {
            Text(food.nameFa)
                .font(GampetooFont.font(size: 14, weight: .semibold))
                .foregroundStyle(.white)
            HStack(spacing: 8) {
                numberField($quantityText, width: 80 - 16, field: .quantity, label: "مقدار")
                unitMenu(food, unit)
            }
            Text("\(QuickAddSupport.faNumber(Double(m.calories))) کالری · \(QuickAddSupport.faNumber(Double(m.protein))) گرم پروتئین")
                .font(GampetooFont.font(size: 14, weight: .regular))
                .foregroundStyle(Color.white.opacity(0.7))
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .gampetooGlassChip(cornerRadius: 12)
    }

    private func macroPanel(_ food: CatalogFoodItem, _ unit: ServingUnit) -> some View {
        let eq = effectiveQuantity
        let m = engine.macrosForServing(item: food, unit: unit, quantity: eq)
        let others = QuickAddSupport.ReversibleMacro.allCases.filter { $0 != macroKey }
            .map { "\(QuickAddSupport.faNumber(Double(QuickAddSupport.macroValue(m, $0)))) \($0.unitLabel) \($0.label)" }
            .joined(separator: " · ")
        return VStack(spacing: 12) {
            Text(food.nameFa)
                .font(GampetooFont.font(size: 14, weight: .semibold))
                .foregroundStyle(.white)
            unitMenu(food, unit)

            HStack(spacing: 4) {
                ForEach(QuickAddSupport.ReversibleMacro.allCases, id: \.self) { key in
                    let disabled = QuickAddSupport.macroDensityPerGram(food, key) <= 0
                    let on = macroKey == key
                    Button {
                        macroKey = key
                        macroValueText = "\(QuickAddSupport.macroValue(engine.macrosForServing(item: food, unit: unit, quantity: 1), key))"
                    } label: {
                        Text(key.label)
                            .font(GampetooFont.font(size: 12, weight: .bold))
                            .foregroundStyle(on ? GampetooColors.avocadoLime : .white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background {
                                if on {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.22))
                                    RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.white.opacity(0.55), lineWidth: 1.5)
                                } else {
                                    Color.clear.gampetooGlassChip(cornerRadius: 8)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .disabled(disabled)
                    .opacity(disabled ? 0.3 : 1)
                }
            }

            HStack(spacing: 8) {
                numberField($macroValueText, width: 96 - 16, field: .macro, label: "مقدار ماکرو")
                Text("\(macroKey.unitLabel) \(macroKey.label) می‌خوام")
                    .font(GampetooFont.font(size: 14, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.7))
            }

            (Text(QuickAddSupport.faNumber(eq)).font(GampetooFont.font(size: 14, weight: .bold)).foregroundColor(GampetooColors.avocadoLime)
             + Text(" \(unit.label) از \(food.nameFa) لازمه").font(GampetooFont.font(size: 14, weight: .regular)).foregroundColor(.white))
                .multilineTextAlignment(.center)

            Text(others)
                .font(GampetooFont.font(size: 12, weight: .regular))
                .foregroundStyle(Color.white.opacity(0.5))
                .multilineTextAlignment(.center)
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .gampetooGlassChip(cornerRadius: 12)
    }

    // MARK: Actions

    /// Falls back to calories when the food has none of the preferred macro.
    private func usableMacro(_ food: CatalogFoodItem, _ preferred: QuickAddSupport.ReversibleMacro) -> QuickAddSupport.ReversibleMacro {
        QuickAddSupport.macroDensityPerGram(food, preferred) > 0 ? preferred : .calories
    }

    private func selectFood(_ entry: CatalogFoodItem) {
        qaDismissKeyboard()
        guard let defaultUnit = entry.servingUnits.first else { return }
        selected = entry
        unit = defaultUnit
        quantityText = "1"
        if macroMode {
            let key = usableMacro(entry, macroKey)
            macroKey = key
            macroValueText = "\(QuickAddSupport.macroValue(engine.macrosForServing(item: entry, unit: defaultUnit, quantity: 1), key))"
        }
    }

    private func toggleMacroMode() {
        if !macroMode, let selected, let unit {
            let key = usableMacro(selected, macroKey)
            macroKey = key
            macroValueText = "\(QuickAddSupport.macroValue(engine.macrosForServing(item: selected, unit: unit, quantity: 1), key))"
        }
        macroMode.toggle()
    }

    private func handleAdd() {
        guard let selected, let unit, effectiveQuantity > 0 else { return }
        qaDismissKeyboard()
        let q = effectiveQuantity
        let macros = engine.macrosForServing(item: selected, unit: unit, quantity: q)
        engine.addLoggedFood(
            QuickAddSupport.makeEntry(food: selected, unit: unit, quantity: q, macros: macros),
            mealId: meal.id, dateISO: dateISO, username: username)
        GampetooHaptics.success()

        justAdded = selected.nameFa
        justAddedToken += 1
        let token = justAddedToken
        self.selected = nil
        self.unit = nil
        quantityText = "1"
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            if token == justAddedToken { justAdded = nil }
        }
    }
}
