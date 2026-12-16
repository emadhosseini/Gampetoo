import SwiftUI
import GampetooCore

/// The "وعده غذایی" panel of `DailyLogPage.tsx` (iOS branch): `MealTabRoot` + `MealLogTab`, without the pill tab bar / pager.
///
///     DailyLogTabContent()                       // own ScrollView (default)
///     DailyLogTabContent(scrollable: false)      // plain stacks, for a pager panel that scrolls itself
///
/// Owns the selected date (`GampetooWeeklyDatePicker`, with the pencil that opens `MealDisplaySettingsContent`),
/// the calorie-mode choice prompt (shown until a mode is saved), `DailyTotalsCard`, one `MealLogCard` per visible slot
/// (daily mode: a single slot titled "وعده‌های غذایی امروز"/"…این روز", totals hidden) and all modals as `.gampetooModal`
/// overlays: add choice -> single foods / AI / manual (the existing quick-add modals, bound to the selected date), the
/// entry editor and the display settings. Overlays attach to the outermost view (outside the ScrollView when
/// `scrollable`), so with `scrollable: false` embed the view in a full-size panel.
///
/// Storage is re-read on every render and `store.revision` is observed, so there is no manual refresh.
public struct DailyLogTabContent: View {
    @Environment(GampetooStore.self) private var store

    /// Wrap the content in a vertical `ScrollView`.
    public var scrollable: Bool

    @State private var selectedDate = DateUtility.todayLocalISO()
    @State private var modal: Modal?
    /// Bumped when display settings are saved: remounts the cards so their start-open state is re-evaluated.
    @State private var displayVersion = 0

    public init(scrollable: Bool = true) {
        self.scrollable = scrollable
    }

    private enum Modal: Equatable {
        case choice(MealSlot)
        case add(MealSlot)
        case ai(MealSlot)
        case manual(MealSlot)
        case edit(MealSlot, LoggedFoodEntry)
        case display
    }

    private var username: String { store.currentUsername ?? "" }

    public var body: some View {
        _ = store.revision
        return Group {
            if scrollable {
                ScrollView(.vertical, showsIndicators: false) { page }
            } else {
                page
            }
        }
        .gampetooModal(isPresented: modalPresented) { modalContent }
    }

    private var modalPresented: Binding<Bool> {
        Binding(get: { modal != nil }, set: { if !$0 { modal = nil } })
    }

    // MARK: Page

    @ViewBuilder
    private var page: some View {
        let engine = store.makeDailyLogEngine()
        if let mode = engine.savedTrackingMode(username: username) {
            VStack(spacing: 0) {
                GampetooWeeklyDatePicker(selectedDate: $selectedDate) {
                    // Same pencil as the workout page's header action: glass-chip, 36pt circle.
                    Button {
                        modal = .display
                    } label: {
                        Image(systemName: "pencil")
                            .font(.system(size: 15, weight: .regular))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .gampetooGlassChip(cornerRadius: 18)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("تنظیم نمایش وعده‌های غذایی")
                }

                mealLogTab(engine: engine, mode: mode)
            }
        } else {
            modePrompt(engine: engine)
        }
    }

    private func mealLogTab(engine: DailyLogEngine, mode: CalorieTrackingMode) -> some View {
        let isToday = selectedDate == DateUtility.todayLocalISO()
        let date = DateUtility.isoToLocalDate(selectedDate) ?? Date()
        // Daily mode has one pseudo-slot and nothing to hide; otherwise resolved against the selected date.
        let slots = mode == .daily ? [MealSlot.dailyModeSlot] : engine.visibleMealSlots(username: username, date: date)
        // Totals sum every slot, hidden ones included.
        let totalSlots = mode == .daily ? [MealSlot.dailyModeSlot] : engine.allMealSlots

        return VStack(spacing: 16) {
            DailyTotalsCard(slots: totalSlots, dateISO: selectedDate, isToday: isToday)

            ForEach(slots) { meal in
                MealLogCard(
                    meal: meal,
                    title: mode == .daily ? (isToday ? "وعده‌های غذایی امروز" : "وعده‌های غذایی این روز") : nil,
                    hideTotals: mode == .daily,
                    dateISO: selectedDate,
                    onAdd: { modal = .choice($0) },
                    onEditEntry: { modal = .edit($0, $1) }
                )
                .id("\(displayVersion)-\(meal.id)")
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 20)
    }

    // MARK: First-visit mode prompt (CalorieModeChoicePrompt)

    private func modePrompt(engine: DailyLogEngine) -> some View {
        VStack(spacing: 16) {
            Text("اول انتخاب کن که می‌خوای کالری رو چه‌طوری ثبت کنی — هر وقت خواستی از منوی کناری می‌تونی عوضش کنی.")
                .font(GampetooFont.font(size: 16, weight: .regular))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)

            HStack(spacing: 12) {
                modeButton("وعده‌ای", mode: .perMeal, engine: engine)
                modeButton("روزانه", mode: .daily, engine: engine)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 24)
        .padding(.bottom, 20)
    }

    private func modeButton(_ title: String, mode: CalorieTrackingMode, engine: DailyLogEngine) -> some View {
        Button {
            engine.setTrackingMode(mode, username: username)
        } label: {
            Text(title)
                .font(GampetooFont.font(size: 16, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .gampetooSelectorPill(cornerRadius: 12)
                .contentShape(Rectangle())
        }
        .buttonStyle(GampetooPressScaleStyle())
    }

    // MARK: Modals

    private func close() { modal = nil }

    @ViewBuilder
    private var modalContent: some View {
        switch modal {
        case .choice(let meal):
            MealAddChoiceContent(
                meal: meal,
                onAdd: { modal = .add(meal) }, onAddAi: { modal = .ai(meal) }, onAddManual: { modal = .manual(meal) },
                onClose: close)
        case .add(let meal):
            AddMealEntryContent(meal: meal, dateISO: selectedDate, onClose: close)
                .id("add-\(meal.id)")
        case .ai(let meal):
            AiMealEntryContent(meal: meal, dateISO: selectedDate, onClose: close)
                .id("ai-\(meal.id)")
        case .manual(let meal):
            ManualMacroEntryContent(meal: meal, onAdd: { entry in
                store.nutritionEngine.addLoggedFood(entry, mealId: meal.id, dateISO: selectedDate, username: username)
                GampetooHaptics.success()
                close()
            }, onClose: close)
            .id("manual-\(meal.id)")
        case .edit(let meal, let entry):
            EditMealEntryContent(
                entry: entry,
                onSave: { quantity in
                    store.makeDailyLogEngine().updateLoggedEntryQuantity(
                        mealId: meal.id, entryId: entry.id, quantity: quantity, dateISO: selectedDate, username: username)
                    close()
                },
                onRemove: {
                    store.makeDailyLogEngine().removeLoggedEntry(
                        mealId: meal.id, entryId: entry.id, dateISO: selectedDate, username: username)
                    close()
                },
                onClose: close)
                .id(entry.id)
        case .display:
            let engine = store.makeDailyLogEngine()
            MealDisplaySettingsContent(
                slots: engine.allMealSlots,
                initial: engine.appSettings(username: username),
                onSave: { hidden, cardDefault, hideWorkout in
                    engine.saveMealDisplaySettings(
                        hiddenMealIds: hidden, mealCardDefault: cardDefault,
                        hideWorkoutMealsOnRestDays: hideWorkout, username: username)
                    displayVersion += 1
                    close()
                },
                onClose: close)
        case nil:
            EmptyView()
        }
    }
}
