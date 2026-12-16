import SwiftUI
import GampetooCore

/// Port of `src/pages/ProgramBuilderPage.tsx` (route `/settings/program`, "تقویم تمرینی").
///
/// Full-screen content view (no background of its own). Modals are `.gampetooModal`s attached to the page root,
/// so the page must fill the screen (or sit inside a `.gampetooModalHost()`).
public struct ProgramBuilderPageView: View {
    private let onBack: () -> Void
    private let onSaved: (() -> Void)?

    @Environment(GampetooStore.self) private var store

    @State private var days: [WorkoutDay] = []
    @State private var isFirstTime = false
    @State private var loaded = false
    @State private var pickerDayId: String?
    @State private var variantDayId: String?
    @State private var startDate = ""
    @State private var startDateModalOpen = false
    @State private var restartConfirmOpen = false
    @State private var pageWidth: CGFloat = 390

    /// - Parameters:
    ///   - onBack: the back chevron (hidden on the first-ever program build, like the web).
    ///   - onSaved: called after a successful save (web: `navigate("/")`). Defaults to `onBack`.
    public init(onBack: @escaping () -> Void, onSaved: (() -> Void)? = nil) {
        self.onBack = onBack
        self.onSaved = onSaved
    }

    private var username: String { store.currentUsername ?? "" }

    private var preference: CalendarPreference {
        store.nutritionEngine.getCalendarPreference(username: username)
    }

    public var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 24) {
                header
                    .padding(.top, 16)
                grid
                HStack(spacing: 12) {
                    ghostButton("+ افزودن روز تمرینی") {
                        days.append(ProgramBuilderLogic.newRestDay())
                    }
                    ghostButton(startDate.isEmpty
                                ? "روز شروع برنامه"
                                : "شروع از \(DateUtility.formatShortDate(startDate, preference: preference))") {
                        startDateModalOpen = true
                    }
                }
                Button(action: handleSave) {
                    Text(isFirstTime ? "شروع برنامه" : "ذخیره تغییرات")
                        .font(GampetooFont.font(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .gampetooGlassAction(cornerRadius: 16)
                        .contentShape(Rectangle())
                }
                .buttonStyle(GampetooPressScaleStyle())
                .disabled(days.isEmpty)
                .opacity(days.isEmpty ? 0.4 : 1)
            }
            .padding(.horizontal, 20)
            .padding(.top, 40)
            .padding(.bottom, 20)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { pageWidth = $0 }
        .overlay { modals }
        .onAppear(perform: load)
    }

    private var header: some View {
        ZStack {
            Text(isFirstTime ? "برنامه تمرینی روزانه رو بساز" : "تقویم تمرینی")
                .font(GampetooFont.font(size: 24, weight: .bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
            if !isFirstTime {
                HStack {
                    Spacer()
                    Button(action: onBack) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 18))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .gampetooGlassChip(cornerRadius: 18)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("بازگشت")
                }
                .environment(\.layoutDirection, .leftToRight) // `right-0` is physical
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var grid: some View {
        _ = store.revision
        let dates = ProgramBuilderLogic.dayDates(count: days.count)
        return VStack(spacing: 12) {
            ForEach(Array(stride(from: 0, to: days.count, by: 2)), id: \.self) { start in
                HStack(spacing: 12) {
                    ForEach(Array(days[start..<min(start + 2, days.count)].enumerated()), id: \.element.id) { offset, day in
                        card(day: day, iso: dates[start + offset])
                    }
                    if start + 1 >= days.count {
                        Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func card(day: WorkoutDay, iso: String) -> some View {
        let isToday = iso == DateUtility.todayLocalISO()
        let locked = isToday && store.workoutEngine.isCompletedOn(dateISO: iso, username: username)
        let date = DateUtility.isoToLocalDate(iso) ?? Date()
        let innerWidth = max(0, (pageWidth - 40 - 12) / 2 - 24)
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)

        return VStack(spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(WeeklyScheduleBuilder.weekdayName(date))
                        .font(GampetooFont.font(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(DateUtility.formatShortDate(iso, preference: preference)
                         + (isToday ? " · امروز" : "") + (locked ? " 🔒" : ""))
                        .font(GampetooFont.font(size: 10))
                        .foregroundStyle(.white.opacity(0.5))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Button {
                    pickerDayId = day.id
                } label: {
                    Text(day.workoutId != nil ? day.title : ProgramBuilderLogic.restTitle)
                        .font(GampetooFont.font(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.trailing) // `text-left` in RTL
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(locked)
                .frame(maxWidth: innerWidth * 0.55, alignment: .trailing)
                .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)

            HStack(spacing: 8) {
                if !locked, let workoutId = day.workoutId,
                   !store.workoutEngine.getVariants(for: workoutId, username: username).isEmpty {
                    Button {
                        variantDayId = day.id
                    } label: {
                        Text(planLabel(day: day, iso: iso, isToday: isToday))
                            .font(GampetooFont.font(size: 10, weight: .medium))
                            .foregroundStyle(.white.opacity(0.7))
                            .lineLimit(1)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .gampetooGlassChip(cornerRadius: 8)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(GampetooPressScaleStyle())
                }
                Spacer(minLength: 0)
                let deleteDisabled = days.count <= 1 || locked
                Button {
                    days.removeAll { $0.id == day.id }
                } label: {
                    Text("حذف")
                        .font(GampetooFont.font(size: 10, weight: .medium))
                        .foregroundStyle(GampetooColors.proteinUnder)
                        .padding(.horizontal, 4)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(deleteDisabled)
                .opacity(deleteDisabled ? 0.3 : 1)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .gampetooGlassPanel(cornerRadius: 16)
        .overlay {
            if isToday {
                shape.fill(GampetooColors.avocadoYellow.opacity(0.12)).allowsHitTesting(false)
                shape.strokeBorder(GampetooColors.avocadoYellow.opacity(0.9), lineWidth: 1.5).allowsHitTesting(false)
            }
        }
        .opacity(locked ? 0.6 : 1)
    }

    private func planLabel(day: WorkoutDay, iso: String, isToday: Bool) -> String {
        let user = username
        let names = WorkoutPlanNames(store: store.kvStore)
        var picked: String?
        if isToday {
            picked = store.workoutEngine.getCompletionFor(dateISO: iso, username: user)?.variantId
                ?? store.workoutEngine.getSession(username: user).selectedVariantId
        }
        return ProgramBuilderLogic.planLabel(
            day: day,
            isToday: isToday,
            pickedVariantId: picked,
            defaultPlanName: { names.defaultPlanName(workoutId: $0, username: user) },
            variantName: { store.workoutEngine.getVariant(id: $0, username: user)?.name }
        )
    }

    private func ghostButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(GampetooFont.font(size: 14, weight: .medium))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.30), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(GampetooPressScaleStyle())
    }

    @ViewBuilder private var modals: some View {
        WorkoutPickerSheet(isPresented: Binding(
            get: { pickerDayId != nil },
            set: { if !$0 { pickerDayId = nil } }
        )) { workoutId in
            guard let id = pickerDayId, let i = days.firstIndex(where: { $0.id == id }) else { return }
            let title = workoutId.flatMap { store.workoutEngine.getWorkout(id: $0, username: username)?.title }
            days[i] = ProgramBuilderLogic.updatingDay(days[i], workoutId: workoutId, workoutTitle: title)
        }

        let variantDay = days.first { $0.id == variantDayId }
        VariantAssignSheet(
            isPresented: Binding(
                get: { variantDayId != nil },
                set: { if !$0 { variantDayId = nil } }
            ),
            workoutId: variantDay?.workoutId,
            initialSelected: variantDay?.assignedVariantIds
        ) { ids in
            guard let id = variantDay?.id, let i = days.firstIndex(where: { $0.id == id }) else { return }
            days[i].assignedVariantIds = ids
        }

        Color.clear
            .gampetooModal(isPresented: $startDateModalOpen) {
                StartDateModalContent(
                    preference: preference,
                    onPick: { startDate = $0; startDateModalOpen = false },
                    onClose: { startDateModalOpen = false }
                )
            }
            .allowsHitTesting(startDateModalOpen)

        Color.clear
            .gampetooModal(isPresented: $restartConfirmOpen) {
                VStack(spacing: 16) {
                    Text("تغییر روز شروع برنامه")
                        .font(GampetooFont.font(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                    Text("با این کار روز اول برنامه دقیقاً \(ProgramBuilderLogic.displayFull(startDate, preference: preference)) می‌شه و برنامه‌ی صفحه‌ی خانه و تمرین از همون روز عوض می‌شه. مطمئنی؟")
                        .font(GampetooFont.font(size: 14))
                        .foregroundStyle(.white.opacity(0.7))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    QAPrimaryButton(title: "تایید و ذخیره") {
                        restartConfirmOpen = false
                        applySave()
                    }
                    QAGhostButton(title: "انصراف") { restartConfirmOpen = false }
                }
            }
            .allowsHitTesting(restartConfirmOpen)
    }

    private func load() {
        guard !loaded, !username.isEmpty else { return }
        loaded = true
        let program = store.programEngine.getActiveProgram(username: username)
        isFirstTime = program.startDate.isEmpty
        days = ProgramBuilderLogic.rotatedDays(
            program.workout.days,
            cycleDayIndex: store.programEngine.cycleDayIndex(username: username)
        )
    }

    private func handleSave() {
        let program = store.programEngine.getActiveProgram(username: username)
        if ProgramBuilderLogic.restartsCycle(isFirstTime: isFirstTime, pickedStartDate: startDate, programStartDate: program.startDate) {
            restartConfirmOpen = true
            return
        }
        applySave()
    }

    private func applySave() {
        let user = username
        guard !user.isEmpty else { return }
        let program = store.programEngine.getActiveProgram(username: user)
        store.programEngine.updateProgram(
            ProgramBuilderLogic.savedProgram(from: program, days: days, pickedStartDate: startDate),
            username: user
        )
        store.notifyMutation(baseKey: SyncKeys.programs)

        if isFirstTime {
            WorkoutCompletionEngine(store: store.kvStore).resetSession(username: user)
            store.notifyMutation(baseKey: SyncKeys.session)
            store.notifyMutation(baseKey: SyncKeys.workoutCompletionLog)
        }

        GampetooWidgetSnapshot.push(store: store)
        GampetooWatchContext.push(store: store)
        let store = self.store
        Task { await store.syncNow() }

        (onSaved ?? onBack)()
    }
}

/// Port of `StartDateModal.tsx`: امروز / انتخاب تاریخ, then a calendar step in the preferred calendar.
private struct StartDateModalContent: View {
    let preference: CalendarPreference
    let onPick: (String) -> Void
    let onClose: () -> Void

    @State private var choosingDate = false
    @State private var calendarDate = DateUtility.todayLocalISO()
    @State private var gridOpen = false

    var body: some View {
        VStack(spacing: 16) {
            if !choosingDate {
                title("روز شروع برنامه")
                QAPrimaryButton(title: "امروز") { onPick(DateUtility.todayLocalISO()) }
                QAPillButton(title: "انتخاب تاریخ") { choosingDate = true }
                QAGhostButton(title: "بستن", action: onClose)
            } else {
                title("از چه تاریخی این چرخه آغاز شود؟")
                if gridOpen {
                    GampetooCalendarGrid(
                        selectedDate: calendarDate,
                        preference: preference,
                        onPick: { calendarDate = $0 },
                        onClose: { gridOpen = false }
                    )
                } else {
                    Button {
                        gridOpen = true
                    } label: {
                        Text(ProgramBuilderLogic.displayFull(calendarDate, preference: preference))
                            .font(GampetooFont.font(size: 16))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(16)
                            .gampetooGlassChip(cornerRadius: 12)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    QAPrimaryButton(title: "تایید") { onPick(calendarDate) }
                    QAGhostButton(title: "بازگشت") { choosingDate = false }
                }
            }
        }
    }

    private func title(_ text: String) -> some View {
        Text(text)
            .font(GampetooFont.font(size: 18, weight: .bold))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
    }
}
