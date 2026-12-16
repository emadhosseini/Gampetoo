import SwiftUI
import GampetooCore

// Content views for the progress dashboard's goal/target modals. Each is the body of one web modal
// (`ModalOverlay > glass-panel space-y-4 rounded-3xl p-6`); present with
// `.gampetooModal(isPresented:title:) { Content(...) }` using the title documented on each type
// (the overlay supplies the card, the 18pt bold title and the 16pt spacing).

// MARK: - CalorieGoalChoiceModal

/// Port of `CalorieGoalChoiceModal.tsx`. Modal title: **"کالری هدف"**.
public struct CalorieGoalChoiceContent: View {
    public let onManual: () -> Void
    public let onCalculate: () -> Void
    public let onClose: () -> Void

    public init(onManual: @escaping () -> Void, onCalculate: @escaping () -> Void, onClose: @escaping () -> Void) {
        self.onManual = onManual
        self.onCalculate = onCalculate
        self.onClose = onClose
    }

    public var body: some View {
        VStack(spacing: 16) {
            // lucide Pencil -> pencil
            Button {
                GampetooHaptics.light()
                onManual()
            } label: {
                label("وارد کردن کالری هدف دستی", systemImage: "pencil")
                    .gampetooSelectorPill(cornerRadius: 16)
            }
            .buttonStyle(GampetooPressScaleStyle())

            // lucide Calculator -> plusminus.circle is closest; `function` reads as a calculator glyph.
            Button {
                GampetooHaptics.light()
                onCalculate()
            } label: {
                label("محاسبه کالری هدف", systemImage: "plus.forwardslash.minus")
                    .gampetooGlassAction(cornerRadius: 16)
            }
            .buttonStyle(GampetooPressScaleStyle())

            QAGhostButton(title: "بستن", action: onClose)
        }
    }

    private func label(_ title: String, systemImage: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage).font(.system(size: 16, weight: .semibold))
            Text(title).font(GampetooFont.font(size: 16, weight: .bold))
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}

// MARK: - CalorieGoalSummaryModal

/// Port of `CalorieGoalSummaryModal.tsx`. Modal title: **"کالری هدف"**.
/// "روند کالری مجاز..." calls `onClose()` then `onOpenCalorieBudget()` (web `goToTrend`).
public struct CalorieGoalSummaryContent: View {
    public let calorieTarget: Int
    public let proteinGrams: Int?
    public let onOpenCalorieBudget: () -> Void
    public let onChange: () -> Void
    public let onClose: () -> Void

    public init(
        calorieTarget: Int, proteinGrams: Int?,
        onOpenCalorieBudget: @escaping () -> Void, onChange: @escaping () -> Void, onClose: @escaping () -> Void
    ) {
        self.calorieTarget = calorieTarget
        self.proteinGrams = proteinGrams
        self.onOpenCalorieBudget = onOpenCalorieBudget
        self.onChange = onChange
        self.onClose = onClose
    }

    public var body: some View {
        VStack(spacing: 16) {
            VStack(spacing: 12) {
                card(title: "کالری هدف روزانه") {
                    value(dashFa(calorieTarget), unit: "کالری")
                }
                card(title: "پروتئین مورد نیاز روزانه") {
                    if let proteinGrams {
                        value(dashFa(proteinGrams), unit: "گرم")
                    } else {
                        Text("برای این، اول وزنت رو ثبت کن")
                            .font(GampetooFont.font(size: 14, weight: .regular))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
            }

            Button {
                onClose()
                onOpenCalorieBudget()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chart.line.uptrend.xyaxis") // lucide TrendingUp
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(GampetooColors.avocadoLime)
                    Text("روند کالری مجاز هفتگی و ماهیانه")
                        .font(GampetooFont.font(size: 14, weight: .medium))
                        .foregroundStyle(.white)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .gampetooGlassChip(cornerRadius: 16)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain) // glass-static

            QAPrimaryButton(title: "تغییر", action: onChange)
            QAGhostButton(title: "بستن", action: onClose)
        }
    }

    private func card<C: View>(title: String, @ViewBuilder content: () -> C) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(GampetooFont.font(size: 12, weight: .regular))
                .foregroundStyle(.white.opacity(0.6))
            content()
        }
        .frame(maxWidth: .infinity)
        .padding(12)
        .gampetooGlassChip(cornerRadius: 16)
    }

    private func value(_ number: String, unit: String) -> some View {
        (Text(number).font(GampetooFont.font(size: 20, weight: .bold)).foregroundStyle(.white)
            + Text(" \(unit)").font(GampetooFont.font(size: 14, weight: .regular)).foregroundStyle(.white.opacity(0.6)))
    }
}

// MARK: - CalorieGoalModal (calculate)

/// Port of `CalorieGoalModal.tsx` (Mifflin-St Jeor calculator). Modal title: **"محاسبه کالری هدف"**.
/// Reads age / height / gender from the profile and the latest weight; saves through
/// `CalorieGoalEngine.saveCalorieProfile` (target, goal, activity, weekly loss, today's weight, gender).
public struct CalorieGoalContent: View {
    public let onSaved: () -> Void
    public let onClose: () -> Void

    @Environment(GampetooStore.self) private var store
    @State private var weeklyLoss = CalorieGoalCalculator.defaultWeeklyLoss
    @State private var activity: ActivityLevel = .light
    @State private var goal: CalorieGoal = .maintain
    @State private var loaded = false

    private static let fallbackAge = 25
    private static let fallbackHeight = 170.0
    private static let fallbackWeight = 70.0

    public init(onSaved: @escaping () -> Void, onClose: @escaping () -> Void) {
        self.onSaved = onSaved
        self.onClose = onClose
    }

    private var username: String { store.currentUsername ?? "" }

    private var resolved: (profile: CalorieGoalCalculator.Profile, missing: [String]) {
        _ = store.revision
        let body = UserBodyProfile.read(store: store.kvStore, username: username)
        let latest = WeightEngine(store: store.kvStore).getLatestWeight(username: username)
        let profile = CalorieGoalCalculator.Profile(
            gender: body.gender ?? .male,
            age: body.age ?? Self.fallbackAge,
            heightCm: body.heightCm ?? Self.fallbackHeight,
            weightKg: latest ?? Self.fallbackWeight,
            activityLevel: activity, goal: goal, weeklyLossGrams: weeklyLoss)
        let missing = [
            body.age == nil ? "تاریخ تولد" : nil,
            body.heightCm == nil ? "قد" : nil,
            latest == nil ? "وزن" : nil,
        ].compactMap { $0 }
        return (profile, missing)
    }

    public var body: some View {
        let r = resolved
        let preview = CalorieGoalCalculator.calculate(r.profile)
        let protein = CalorieGoalCalculator.proteinGrams(weightKg: r.profile.weightKg, goal: goal)

        VStack(spacing: 16) {
            HStack(spacing: 8) {
                stat("سن", dashFa(r.profile.age), "سال")
                stat("قد", dashFa(r.profile.heightCm), "سانتی‌متر")
                stat("وزن", dashFa(Int((r.profile.weightKg).rounded())), "کیلوگرم")
            }
            .padding(12)
            .gampetooGlassChip(cornerRadius: 12)

            if !r.missing.isEmpty {
                Text("\(r.missing.joined(separator: " و ")) توی حساب کاربری ثبت نشده، پس فعلاً یک عدد پیش‌فرض برای محاسبه استفاده شده. برای نتیجه‌ی دقیق‌تر از صفحه‌ی حساب کاربری ثبتش کن.")
                    .font(GampetooFont.font(size: 12, weight: .regular))
                    .lineSpacing(4)
                    .foregroundStyle(.white.opacity(0.6))
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            section("سطح فعالیت") {
                let levels = ActivityLevel.allCases
                VStack(spacing: 8) {
                    ForEach(0..<2, id: \.self) { row in
                        HStack(spacing: 8) {
                            ForEach(levels[row * 2..<row * 2 + 2], id: \.self) { level in
                                DashChoiceButton(
                                    title: CalorieGoalCalculator.label(level),
                                    hint: CalorieGoalCalculator.hint(level), active: activity == level
                                ) { activity = level }
                            }
                        }
                    }
                }
            }

            VStack(spacing: 12) {
                section("هدف") {
                    HStack(spacing: 8) {
                        ForEach(CalorieGoal.allCases, id: \.self) { g in
                            DashChoiceButton(title: CalorieGoalCalculator.label(g), active: goal == g) { goal = g }
                        }
                    }
                }

                if goal == .lose {
                    section("کاهش وزن در هفته") {
                        HStack(spacing: 8) {
                            ForEach(CalorieGoalCalculator.weeklyLossRates, id: \.self) { grams in
                                DashChoiceButton(
                                    title: grams == 1000 ? "۱ کیلو" : "\(dashFa(grams)) گرم",
                                    active: weeklyLoss == grams
                                ) { weeklyLoss = grams }
                            }
                        }
                    }
                }
            }

            VStack(spacing: 4) {
                Text("هدف کالری روزانه‌ی تو")
                    .font(GampetooFont.font(size: 12, weight: .regular))
                    .foregroundStyle(.white.opacity(0.6))
                Text(dashFa(preview.target))
                    .font(GampetooFont.font(size: 30, weight: .bold))
                    .foregroundStyle(.white)
                Text("سوخت‌وساز پایه \(dashFa(preview.bmr)) · نیاز روزانه \(dashFa(preview.tdee))")
                    .font(GampetooFont.font(size: 12, weight: .regular))
                    .foregroundStyle(.white.opacity(0.5))
                    .padding(.top, 4)
            }
            .frame(maxWidth: .infinity)
            .padding(16)
            .gampetooGlassChip(cornerRadius: 16)

            HStack(spacing: 8) {
                Text("پروتئین مورد نیاز روزانه")
                    .font(GampetooFont.font(size: 12, weight: .regular))
                    .foregroundStyle(.white.opacity(0.6))
                Text(dashFa(protein))
                    .font(GampetooFont.font(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                Text("گرم")
                    .font(GampetooFont.font(size: 12, weight: .regular))
                    .foregroundStyle(.white.opacity(0.6))
            }
            .frame(maxWidth: .infinity)
            .padding(12)
            .gampetooGlassChip(cornerRadius: 16)

            DashModalButtons(saveTitle: "ذخیره هدف", onSave: { save(r.profile) }, onClose: onClose)
        }
        .onAppear(perform: load)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        let engine = store.makeCalorieGoalEngine()
        weeklyLoss = engine.weeklyLossGrams(username: username)
        activity = engine.activityLevel(username: username) ?? .light
        goal = engine.calorieGoal(username: username) ?? .maintain
    }

    private func save(_ profile: CalorieGoalCalculator.Profile) {
        store.makeCalorieGoalEngine().saveCalorieProfile(profile, username: username)
        onSaved()
        onClose()
    }

    private func stat(_ title: String, _ value: String, _ unit: String) -> some View {
        VStack(spacing: 2) {
            Text(title).font(GampetooFont.font(size: 12, weight: .regular)).foregroundStyle(.white.opacity(0.6))
            (Text(value).font(GampetooFont.font(size: 16, weight: .bold)).foregroundStyle(.white)
                + Text(" \(unit)").font(GampetooFont.font(size: 12, weight: .regular)).foregroundStyle(.white.opacity(0.6)))
        }
        .frame(maxWidth: .infinity)
    }

    private func section<C: View>(_ title: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(GampetooFont.font(size: 14, weight: .regular))
                .foregroundStyle(.white.opacity(0.6))
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - TargetCaloriesModal (manual)

/// `Stepper` of `TargetCaloriesModal.tsx`: label (right aligned) over a `selector-pill` row `[-] value [+]`.
struct DashStepper: View {
    let label: String
    @Binding var value: Int
    var step = 50
    var unit: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(GampetooFont.font(size: 14, weight: .regular))
                .foregroundStyle(.white.opacity(0.6))
            HStack {
                button("minus", "کم کردن") { value = max(0, value - step) }
                Spacer(minLength: 0)
                Group {
                    if let unit {
                        Text(dashFa(value)).font(GampetooFont.font(size: 24, weight: .bold)).foregroundStyle(.white)
                            + Text(" \(unit)").font(GampetooFont.font(size: 14, weight: .regular)).foregroundStyle(.white.opacity(0.6))
                    } else {
                        Text(dashFa(value)).font(GampetooFont.font(size: 24, weight: .bold)).foregroundStyle(.white)
                    }
                }
                Spacer(minLength: 0)
                button("plus", "زیاد کردن") { value += step }
            }
            .padding(12)
            .gampetooSelectorPill(cornerRadius: 12)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func button(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button {
            GampetooHaptics.selection()
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

private struct DashMacroFields: View {
    var title: String?
    @Binding var protein: Int
    @Binding var carbs: Int
    @Binding var fat: Int
    @Binding var fiber: Int

    var body: some View {
        VStack(spacing: 12) {
            if let title {
                Text(title)
                    .font(GampetooFont.font(size: 14, weight: .regular))
                    .foregroundStyle(.white.opacity(0.6))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            DashStepper(label: "پروتئین", value: $protein, step: 5, unit: "گرم")
            DashStepper(label: "کربوهیدرات", value: $carbs, step: 5, unit: "گرم")
            DashStepper(label: "چربی", value: $fat, step: 5, unit: "گرم")
            DashStepper(label: "فیبر", value: $fiber, step: 5, unit: "گرم")
        }
    }
}

/// Port of `TargetCaloriesModal.tsx`: manual daily calorie target (single, or separate training/rest days),
/// goal picker, optional protein/carb/fat/fiber targets. Modal title: **"کالری هدف روزانه"**.
public struct TargetCaloriesContent: View {
    public let onSaved: () -> Void
    public let onClose: () -> Void

    @Environment(GampetooStore.self) private var store
    @State private var mode: CalorieTargetMode = .single
    @State private var calories = MacroTargetDefaults.calories
    @State private var training = MacroTargetDefaults.calories
    @State private var rest = MacroTargetDefaults.calories
    @State private var goal: CalorieGoal = .maintain
    @State private var macrosEnabled = false
    @State private var single = [150, 200, 60, 25]
    @State private var trainingMacros = [150, 200, 60, 25]
    @State private var restMacros = [150, 200, 60, 25]
    @State private var loaded = false

    public init(onSaved: @escaping () -> Void, onClose: @escaping () -> Void) {
        self.onSaved = onSaved
        self.onClose = onClose
    }

    private var username: String { store.currentUsername ?? "" }

    private func binding(_ array: Binding<[Int]>, _ i: Int) -> Binding<Int> {
        Binding(get: { array.wrappedValue[i] }, set: { array.wrappedValue[i] = $0 })
    }

    private func fields(_ title: String?, _ array: Binding<[Int]>) -> some View {
        DashMacroFields(title: title, protein: binding(array, 0), carbs: binding(array, 1),
                        fat: binding(array, 2), fiber: binding(array, 3))
    }

    public var body: some View {
        let weight = WeightEngine(store: store.kvStore).getLatestWeight(username: username)

        VStack(spacing: 16) {
            HStack(spacing: 8) {
                modeButton(.single, "یک کالری هدف")
                modeButton(.dual, "تمرین/استراحت جدا")
            }

            if mode == .dual {
                DashStepper(label: "روزهای تمرین", value: $training)
                DashStepper(label: "روزهای استراحت", value: $rest)
            } else {
                DashStepper(label: "کالری هدف", value: $calories)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("هدفت چیه؟")
                    .font(GampetooFont.font(size: 14, weight: .regular))
                    .foregroundStyle(.white.opacity(0.6))
                HStack(spacing: 8) {
                    ForEach(CalorieGoal.allCases, id: \.self) { option in
                        DashChoiceButton(title: CalorieGoalCalculator.label(option), active: goal == option) { goal = option }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(weight.map {
                "پیشنهاد بر اساس وزن: \(dashFa(CalorieGoalCalculator.proteinGrams(weightKg: $0, goal: goal))) گرم پروتئین در روز"
            } ?? "برای پیشنهاد پروتئین بر اساس وزن، اول وزنت رو ثبت کن")
                .font(GampetooFont.font(size: 14, weight: .regular))
                .foregroundStyle(.white.opacity(0.7))
                .frame(maxWidth: .infinity)
                .padding(12)
                .gampetooGlassChip(cornerRadius: 12)

            Button {
                GampetooHaptics.selection()
                macrosEnabled.toggle()
            } label: {
                HStack {
                    Text("هدف پروتئین، کربوهیدرات، چربی و فیبر")
                        .font(GampetooFont.font(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 8)
                    Text(macrosEnabled ? "روشن" : "خاموش")
                        .font(GampetooFont.font(size: 12, weight: .regular))
                        .foregroundStyle(.white.opacity(0.6))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity)
                .background {
                    if macrosEnabled {
                        ZStack {
                            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.22))
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.55), lineWidth: 1.5)
                        }
                    } else {
                        Color.clear.gampetooSelectorPill(cornerRadius: 12)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(GampetooPressScaleStyle())

            if macrosEnabled {
                if mode == .dual {
                    fields("ماکروهای روزهای تمرین", $trainingMacros)
                    fields("ماکروهای روزهای استراحت", $restMacros)
                } else {
                    fields(nil, $single)
                }
            }

            DashModalButtons(onSave: save, onClose: onClose)
        }
        .onAppear(perform: load)
    }

    private func modeButton(_ value: CalorieTargetMode, _ title: String) -> some View {
        DashChoiceButton(title: title, active: mode == value) { mode = value }
    }

    private func arr(_ v: MacroTargetValues) -> [Int] {
        let d = MacroTargetDefaults.withDefaults(v)
        return [d.protein, d.carbs, d.fat, d.fiber].map { Int(($0 ?? 0).rounded()) }
    }

    private func values(_ a: [Int]) -> MacroTargetValues {
        MacroTargetValues(protein: Double(a[0]), carbs: Double(a[1]), fat: Double(a[2]), fiber: Double(a[3]))
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        let engine = store.makeDailyLogEngine()
        mode = engine.calorieTargetMode(username: username)
        calories = engine.calorieTarget(username: username).map { Int($0.rounded()) } ?? MacroTargetDefaults.calories
        let dual = engine.dualCalorieTargets(username: username)
        training = dual.training.map { Int($0.rounded()) } ?? MacroTargetDefaults.calories
        rest = dual.rest.map { Int($0.rounded()) } ?? MacroTargetDefaults.calories
        goal = engine.calorieGoal(username: username) ?? .maintain
        let s = engine.singleMacroTargets(username: username)
        let d = engine.dualMacroTargets(username: username)
        macrosEnabled = MacroTargetDefaults.anySaved(single: s, training: d.training, rest: d.rest)
        single = arr(s)
        trainingMacros = arr(d.training)
        restMacros = arr(d.rest)
    }

    private func save() {
        let engine = store.makeDailyLogEngine()
        engine.setCalorieTargetMode(mode, username: username)
        if mode == .dual {
            engine.setDualCalorieTargets(training: Double(training), rest: Double(rest), username: username)
        } else {
            engine.setCalorieTarget(Double(calories), username: username)
        }
        if macrosEnabled {
            if mode == .dual {
                engine.setDualMacroTargets(training: values(trainingMacros), rest: values(restMacros), username: username)
            } else {
                engine.setSingleMacroTargets(values(single), username: username)
            }
        } else {
            engine.clearMacroTargets(username: username)
        }
        store.makeCalorieGoalEngine().setCalorieGoal(goal, username: username)
        onSaved()
        onClose()
    }
}

// MARK: - TargetWeightModal

/// Port of `TargetWeightModal.tsx` (kg + grams wheels, default 70). Modal title: **"وزن هدف"**.
public struct TargetWeightContent: View {
    public let onSaved: () -> Void
    public let onClose: () -> Void

    @Environment(GampetooStore.self) private var store
    @State private var kg = 70
    @State private var grams = 0
    @State private var loaded = false

    public init(onSaved: @escaping () -> Void, onClose: @escaping () -> Void) {
        self.onSaved = onSaved
        self.onClose = onClose
    }

    public var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 0) {
                GampetooWheelColumn(values: Array(0...250), selection: $kg, width: 64)
                Text(".")
                    .font(GampetooFont.font(size: 24, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.bottom, 4)
                GampetooWheelColumn(
                    values: Array(0...99), selection: $grams,
                    format: { dashFa(String(format: "%02d", $0)) }, width: 56)
            }
            .environment(\.layoutDirection, .leftToRight)
            .frame(maxWidth: .infinity)

            DashModalButtons(onSave: save, onClose: onClose)
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            let current = store.makeWeightEngine().getTargetWeight(username: store.currentUsername ?? "") ?? 70
            let clamped = min(250, max(0, current))
            var k = Int(clamped.rounded(.down))
            var g = Int(((clamped - Double(k)) * 100).rounded())
            if g >= 100 { g = 0; k = min(250, k + 1) }
            kg = k
            grams = g
        }
    }

    private func save() {
        let weight = ((Double(kg) + Double(grams) / 100) * 100).rounded() / 100
        store.makeWeightEngine().setTargetWeight(weight, username: store.currentUsername ?? "")
        onSaved()
        onClose()
    }
}

private func dashFa(_ s: String) -> String { DateUtility.toPersianDigits(s) }

// MARK: - WaterGoalModal

/// Port of `WaterGoalModal.tsx` (4...16 glasses). Modal title: **"هدف روزانه آب"**.
/// Unlike web (`onSaved` closes), `onSaved` is called after the write and the content does not close itself;
/// the caller dismisses (the dashboard row does).
public struct WaterGoalContent: View {
    public let onSaved: () -> Void
    public let onClose: () -> Void

    @Environment(GampetooStore.self) private var store
    @State private var goal = NutritionEngine.defaultWaterGoal
    @State private var loaded = false

    public init(onSaved: @escaping () -> Void, onClose: @escaping () -> Void) {
        self.onSaved = onSaved
        self.onClose = onClose
    }

    public var body: some View {
        VStack(spacing: 16) {
            Text("هر روز چند لیوان آب می‌خوای بخوری؟")
                .font(GampetooFont.font(size: 14, weight: .regular))
                .foregroundStyle(.white.opacity(0.6))

            HStack(spacing: 24) {
                roundButton("minus", "کم کردن") { goal = max(NutritionEngine.minWaterGoal, goal - 1) }
                Text(dashFa(goal))
                    .font(GampetooFont.font(size: 30, weight: .bold))
                    .foregroundStyle(.white)
                roundButton("plus", "زیاد کردن") { goal = min(NutritionEngine.maxWaterGoal, goal + 1) }
            }

            DashModalButtons(onSave: save, onClose: onClose)
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            goal = store.waterGoal
        }
    }

    private func save() {
        store.setWaterGoal(goal)
        onSaved()
    }

    private func roundButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button {
            GampetooHaptics.selection()
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .gampetooGlassChip(cornerRadius: 22)
        }
        .buttonStyle(GampetooPressScaleStyle())
        .accessibilityLabel(label)
    }
}

// MARK: - WeightHistoryModal

/// Port of `WeightHistoryModal.tsx` (newest first, delete per row, list max 384pt). Modal title: **"تاریخچه وزن"**.
/// `onChange` fires after every deletion.
public struct WeightHistoryContent: View {
    public let onChange: () -> Void
    public let onClose: () -> Void

    @Environment(GampetooStore.self) private var store

    public init(onChange: @escaping () -> Void, onClose: @escaping () -> Void) {
        self.onChange = onChange
        self.onClose = onClose
    }

    private var username: String { store.currentUsername ?? "" }

    public var body: some View {
        _ = store.revision
        let entries = store.makeWeightEngine().getWeightLog(username: username).sorted { $0.date > $1.date }
        let calendar = store.nutritionEngine.getCalendarPreference(username: username)

        return VStack(spacing: 16) {
            if entries.isEmpty {
                Text("هنوز وزنی ثبت نکردی.")
                    .font(GampetooFont.font(size: 14, weight: .regular))
                    .foregroundStyle(.white)
                    .padding(.vertical, 16)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 8) {
                        ForEach(entries, id: \.id) { entry in
                            let dateText = DateUtility.formatShortDate(entry.date, preference: calendar)
                            HStack(spacing: 8) {
                                Text(dateText)
                                    .font(GampetooFont.font(size: 14, weight: .regular))
                                    .foregroundStyle(.white.opacity(0.7))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text("\(dashFa(entry.weight)) کیلوگرم")
                                    .font(GampetooFont.font(size: 14, weight: .bold))
                                    .foregroundStyle(.white)
                                Button {
                                    GampetooHaptics.light()
                                    _ = store.makeWeightEngine().deleteWeightEntry(id: entry.id, username: username)
                                    onChange()
                                } label: {
                                    Image(systemName: "xmark") // lucide X
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(.white)
                                        .frame(width: 28, height: 28)
                                        .contentShape(Circle())
                                }
                                .buttonStyle(GampetooPressScaleStyle())
                                .accessibilityLabel("حذف وزن \(dateText)")
                            }
                            .padding(12)
                            .gampetooGlassChip(cornerRadius: 12)
                        }
                    }
                }
                .frame(maxHeight: 384)
                .fixedSize(horizontal: false, vertical: true)
            }

            QAGhostButton(title: "بستن", action: onClose)
        }
    }
}
