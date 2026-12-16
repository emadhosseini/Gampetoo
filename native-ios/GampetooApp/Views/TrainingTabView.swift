import SwiftUI
import GampetooCore

private enum TrainingSubTab: Hashable {
    case workout
    case activity
}

/// Everything `WorkoutPage` derives on a render, computed once (the web recomputes it inline each render).
private struct WorkoutPageContext {
    var plan: TodayPlan
    var started: Bool
    var workout: WorkoutDefinition?
    var exercises: [Exercise]
    var checkedIds: Set<String>
    var orderKey: String?
    var ordered: [Exercise]
    var warmupExercises: [Exercise]
    var specializedWarmup: SpecializedWarmup?
    var enabledWarmupGroups: [WarmupGroup]
    var gender: Gender?
}

/// Native counterpart of `DailyProgramPage.tsx` (iOS branch) + `WorkoutPage.tsx`:
/// pill tab bar ("برنامه تمرینی" / "فعالیت") over swipeable pages inside one vertical scroll view.
///
/// - `onOpenWorkoutLibrary`: web `navigate('/settings/workouts/<type>')`; receives the workout type (nil = whole library).
public struct TrainingTabView: View {
    @Environment(GampetooStore.self) private var store

    private let onOpenWorkoutLibrary: (String?) -> Void

    public init(onOpenWorkoutLibrary: @escaping (String?) -> Void = { _ in }) {
        self.onOpenWorkoutLibrary = onOpenWorkoutLibrary
    }

    @State private var subTab: TrainingSubTab = .workout

    // WorkoutPage state
    @State private var confirmOpen = false
    @State private var resetKey = 0
    @State private var addCaloriesToActivity = true
    @State private var walkConfirmOpen = false
    @State private var walkResetKey = 0
    @State private var reorderMode = false
    @State private var reorderList: [Exercise] = []
    @State private var editChoiceOpen = false
    @State private var changingPlan = false
    @State private var warmupOpen = false
    @State private var scheduleOpen = false
    @State private var forgotOpen = false
    @State private var expanded: [String: Bool] = [:]
    @State private var exerciseOverlay: ExerciseOverlay?
    @State private var chartExercise: Exercise?
    @State private var chartOpen = false
    /// Bumped after local mutations (web `forceRerender`) on top of the store's own `revision`.
    @State private var tick = 0

    private var username: String { store.currentUsername ?? "" }

    private var resolver: TodayPlanResolver {
        TodayPlanResolver(
            programEngine: store.programEngine, workoutEngine: store.workoutEngine,
            names: WorkoutPlanNames(store: store.kvStore))
    }

    // MARK: - Body

    public var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 0) {
                GampetooPillTabBar(
                    items: GampetooPillTabItem.trainingTabs(workout: TrainingSubTab.workout, activity: .activity),
                    selection: $subTab)

                GampetooSwipeablePages(ids: [TrainingSubTab.workout, .activity], selection: $subTab) { id in
                    switch id {
                    case .workout: workoutPanel
                    case .activity: ActivityTabView(scrollable: false)
                    }
                }
            }
            .padding(.bottom, 144) // pb-36
        }
        .refreshable { await store.syncNow() }
        .gampetooModalHost() // modals declared inside pager panels centre on the screen, not the panel
        .overlay { WeeklyScheduleSheet(isPresented: $scheduleOpen) }
        .overlay { ForgotYesterdaySheet(isPresented: $forgotOpen, onConfirmed: forgotConfirmed) }
        .overlay { completeSheet }
        .overlay {
            WalkCompleteSheet(
                isPresented: $walkConfirmOpen,
                onCancel: { walkConfirmOpen = false; walkResetKey += 1 },
                onConfirm: finishWalk)
        }
        .overlay { editChoiceOverlay }
        .overlay { ExerciseOverlayHost(overlay: $exerciseOverlay, onNoteSaved: { _ in pushExternalContexts() }) }
        .overlay {
            ExerciseProgressChartSheet(
                isPresented: $chartOpen, exerciseId: chartExercise?.id ?? "", exerciseName: chartExercise?.name ?? "")
        }
    }

    // MARK: - Context

    private func makeContext() -> WorkoutPageContext {
        _ = store.revision
        _ = tick
        let plan = resolver.resolve(username: username)
        let engine = store.workoutEngine
        let session = engine.getSession(username: username)
        let workout = plan.effectiveWorkoutType.flatMap {
            engine.getWorkoutWithVariant(workoutType: $0, variantId: plan.effectiveVariantId, username: username)
        }
        let exercises = (workout?.groups.flatMap(\.exercises) ?? []).filter(\.enabled)
        let orderKey = plan.effectiveWorkoutType.map { "\($0):\(plan.effectiveVariantId ?? WorkoutVariant.defaultId)" }
        let ordered = orderKey.map { engine.applyExerciseOrder(exercises, orderKey: $0, username: username) } ?? exercises
        let warmupEngine = WarmupEngine(store: store.kvStore)
        let specialized = plan.workoutType.flatMap { warmupEngine.getSpecializedWarmup(workoutType: $0, username: username) }
        return WorkoutPageContext(
            plan: plan,
            started: store.programEngine.hasProgramStarted(username: username),
            workout: workout, exercises: exercises,
            checkedIds: Set(session.checkedExercises),
            orderKey: orderKey, ordered: ordered,
            warmupExercises: WarmupEngine.generalWarmupExercises(from: engine.getLibrary(username: username)),
            specializedWarmup: specialized,
            enabledWarmupGroups: (specialized?.groups ?? []).filter(\.enabled),
            gender: UserBodyProfile.read(store: store.kvStore, username: username).gender)
    }

    // MARK: - Workout panel (WorkoutPage.tsx)

    @ViewBuilder private var workoutPanel: some View {
        let ctx = makeContext()
        let plan = ctx.plan
        Group {
            if !ctx.started {
                notStartedCard
            } else if plan.showChooser(changingPlan: changingPlan) {
                chooserScreen(ctx)
            } else if !plan.isWorkout {
                restDayScreen(ctx)
            } else if ctx.workout == nil || ctx.exercises.isEmpty {
                emptyWorkoutScreen(ctx)
            } else {
                workoutScreen(ctx)
            }
        }
        .onChange(of: syncKey(plan), initial: true) { _, _ in pushExternalContexts() }
    }

    private func syncKey(_ plan: TodayPlan) -> String {
        "\(plan.effectiveWorkoutType ?? "-")|\(plan.effectiveVariantId ?? "-")|\(plan.day.activity.rawValue)|\(plan.sessionCompleted)"
    }

    private func pushExternalContexts() {
        GampetooWatchContext.push(store: store)
        GampetooWidgetSnapshot.push(store: store)
    }

    private func pagePadding<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        content()
            .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 20)
    }

    private func header(
        title: String, belowTitle: String? = nil, onEdit: (() -> Void)? = nil
    ) -> some View {
        WorkoutHeaderView(
            title: title, belowTitle: belowTitle, showForgotButton: true,
            onEditWorkout: onEdit, onForgot: { forgotOpen = true }
        ) {
            WeeklyScheduleButton { scheduleOpen = true }
        }
    }

    private var notStartedCard: some View {
        pagePadding {
            Text("امروز تمرینی نداری")
                .font(GampetooFont.font(size: 20, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(24)
                .gampetooGlassPanel(cornerRadius: 24)
        }
    }

    private func chooserScreen(_ ctx: WorkoutPageContext) -> some View {
        let plan = ctx.plan
        return pagePadding {
            VStack(spacing: 16) {
                header(title: plan.day.title)
                Text("امروز کدوم برنامه رو می‌خوای انجام بدی؟")
                    .font(GampetooFont.font(size: 16))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                VStack(spacing: 8) {
                    ForEach(plan.chooserOptions(changingPlan: changingPlan), id: \.self) { variantId in
                        Button {
                            store.workoutEngine.setSelectedVariant(variantId, username: username)
                            changingPlan = false
                            tick += 1
                        } label: {
                            Text(resolver.planLabel(variantId: variantId, workoutType: plan.workoutType, username: username))
                                .font(GampetooFont.font(size: 16, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 16)
                                .gampetooSelectorPill(cornerRadius: 16)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(GampetooPressScaleStyle())
                    }
                }
            }
        }
    }

    private func completedCapsule(_ text: String) -> some View {
        Text(text)
            .font(GampetooFont.font(size: 18, weight: .semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .gampetooGlassPanel(cornerRadius: 30)
            .padding(.top, 24) // mt-6
    }

    private func restDayScreen(_ ctx: WorkoutPageContext) -> some View {
        pagePadding {
            VStack(spacing: 24) {
                header(title: "روز استراحت")

                VStack(spacing: 12) {
                    BundleAssetImage(CharacterIcons.walkIconName(gender: ctx.gender))
                        .scaledToFit()
                        .frame(width: 96, height: 96)
                        .accessibilityHidden(true)
                    Text("استراحت و پیاده روی سبک به مدت ۴۵ تا ۶۰ دقیقه")
                        .font(GampetooFont.font(size: 14))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(24)
                .gampetooGlassPanel(cornerRadius: 24)

                if !ctx.plan.sessionCompleted {
                    CompleteWorkoutButtonView(label: "پیاده روی امروز رو انجام دادم 💪🏻", style: .accent) {
                        walkConfirmOpen = true
                    }
                    .id(walkResetKey)
                } else {
                    completedCapsule("تمرین امروز رو انجام دادی☺️")
                }
            }
        }
    }

    private func emptyWorkoutScreen(_ ctx: WorkoutPageContext) -> some View {
        pagePadding {
            VStack(spacing: 24) {
                header(title: ctx.plan.day.title)

                Text("برای این تمرین هنوز حرکتی انتخاب نشده.")
                    .font(GampetooFont.font(size: 16))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(20) // p-2 + m-3
                    .gampetooGlassPanel(cornerRadius: 24)

                if !ctx.plan.sessionCompleted {
                    CompleteWorkoutButtonView(label: "رفتن به کتابخانه تمرین‌ها") {
                        onOpenWorkoutLibrary(ctx.plan.workoutType)
                    }
                } else {
                    completedCapsule("تمرین امروز رو انجام دادی ☺️")
                }
            }
        }
    }

    // MARK: Full workout

    private func workoutScreen(_ ctx: WorkoutPageContext) -> some View {
        let plan = ctx.plan
        let title = ctx.workout?.title ?? ""
        let blocks = SupersetEngine.buildDisplayBlocks(ordered: ctx.ordered, checkedIds: ctx.checkedIds)
        let checkedForSummary = ctx.exercises.filter { ctx.checkedIds.contains($0.id) }
        let summaryCount = checkedForSummary.count
        let summarySets = checkedForSummary.reduce(0) { $0 + $1.sets }

        return pagePadding {
            VStack(spacing: 24) {
                header(title: title, belowTitle: plan.resolvedVariantName, onEdit: { editChoiceOpen = true })

                warmupRow(ctx)

                if !reorderMode {
                    VStack(spacing: 16) {
                        ForEach(blocks) { block in
                            blockView(block, ctx: ctx)
                        }
                    }
                    .animation(ExerciseCardView.layoutSpring, value: blocks.map(\.id))
                } else {
                    reorderListView(ctx)
                    reorderButtons(ctx)
                }

                if !plan.sessionCompleted && !reorderMode {
                    CompleteWorkoutButtonView(label: "تمرین امروز رو انجام دادم 💪🏻", style: .accent) {
                        confirmOpen = true
                    }
                    .id(resetKey)
                }

                if plan.sessionCompleted {
                    VStack(spacing: 12) {
                        Text("تمرین امروز رو انجام دادی☺️")
                            .font(GampetooFont.font(size: 18, weight: .semibold))
                            .foregroundStyle(.white)
                        Text("خلاصه تمرین امروز")
                            .font(GampetooFont.font(size: 14))
                            .foregroundStyle(Color.white.opacity(0.7))
                        WorkoutSummaryView(exercises: summaryCount, sets: summarySets)
                    }
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(20)
                    .gampetooGlassPanel(cornerRadius: 24)
                    .padding(.top, 24) // mt-6
                }
            }
        }
    }

    private func warmupRow(_ ctx: WorkoutPageContext) -> some View {
        HStack(alignment: .top, spacing: 12) {
            WarmupBlockView(exercises: ctx.warmupExercises, compact: true, open: $warmupOpen)
                .frame(maxWidth: .infinity, alignment: .top)
            if let specialized = ctx.specializedWarmup {
                SpecializedWarmupBlockView(
                    title: "🎯 \(specialized.title)", groups: ctx.enabledWarmupGroups, compact: true, open: $warmupOpen)
                    .frame(maxWidth: .infinity, alignment: .top)
            }
        }
    }

    private func expandedBinding(_ id: String) -> Binding<Bool> {
        Binding(get: { expanded[id] ?? false }, set: { expanded[id] = $0 })
    }

    private func exerciseCard(
        _ exercise: Exercise, ctx: WorkoutPageContext, nested: Bool = false, nextName: String? = nil
    ) -> some View {
        let workoutId = ctx.plan.effectiveWorkoutType ?? ""
        let variantId = ctx.plan.effectiveVariantId ?? WorkoutVariant.defaultId
        return RestAwareCard(exerciseId: exercise.id) { secondsLeft in
            ExerciseCardView(
                exercise: exercise,
                checked: ctx.checkedIds.contains(exercise.id),
                workoutId: workoutId, variantId: variantId,
                expanded: expandedBinding(exercise.id),
                nestedInSuperset: nested, supersetNextName: nextName,
                onToggleChecked: { toggle(exercise) },
                onSetLogged: { ex, _, completed, total in setLogged(ex, completed: completed, total: total, ctx: ctx) },
                restSecondsLeft: secondsLeft,
                onCancelRest: { RestTimerController.shared.skip(); pushExternalContexts() },
                onEditNote: { ex in exerciseOverlay = .note(workoutId: workoutId, variantId: variantId, exercise: ex) },
                onShowDescription: { ex in exerciseOverlay = .description(ex) },
                onShowChart: { ex in chartExercise = ex; chartOpen = true })
        }
    }

    @ViewBuilder private func blockView(_ block: WorkoutDisplayBlock, ctx: WorkoutPageContext) -> some View {
        switch block {
        case .single(let exercise, _):
            exerciseCard(exercise, ctx: ctx)
        case .superset(_, let members, let allChecked):
            VStack(spacing: 8) {
                HStack {
                    HStack(spacing: 6) {
                        Image(systemName: "bolt").font(.system(size: 12, weight: .semibold))
                        Text("سوپرست · \(DateUtility.toPersianDigits(String(members.count))) حرکت")
                            .font(GampetooFont.font(size: 11, weight: .bold))
                    }
                    .foregroundStyle(GampetooColors.avocadoYellow)
                    .padding(.horizontal, 10).padding(.vertical, 2)
                    .background(Capsule().fill(GampetooColors.avocadoYellow.opacity(0.15)))
                    Spacer(minLength: 0)
                    Text("پشت‌سرهم انجام بده")
                        .font(GampetooFont.font(size: 10.5))
                        .foregroundStyle(Color.white.opacity(0.5))
                }
                .padding(.horizontal, 4)

                VStack(spacing: 6) {
                    ForEach(Array(members.enumerated()), id: \.element.id) { idx, exercise in
                        exerciseCard(
                            exercise, ctx: ctx, nested: true,
                            nextName: idx + 1 < members.count ? members[idx + 1].name : nil)
                        if idx < members.count - 1 {
                            HStack(spacing: 4) {
                                Image(systemName: "link").font(.system(size: 10, weight: .semibold))
                                Text("سوپرست").font(GampetooFont.font(size: 10, weight: .semibold))
                            }
                            .foregroundStyle(GampetooColors.avocadoYellow.opacity(0.9))
                            .padding(.horizontal, 8).padding(.vertical, 2)
                            .background(Capsule().fill(GampetooColors.avocadoYellow.opacity(0.12)))
                            .padding(.vertical, 2)
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            .padding(12)
            .gampetooGlassPanel(cornerRadius: 24)
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(GampetooColors.avocadoYellow.opacity(0.30), lineWidth: 1))
            .opacity(allChecked ? 0.55 : 1)
            .animation(.easeInOut(duration: 0.15), value: allChecked)
        }
    }

    // MARK: Reorder mode

    private func moveReorderItem(_ index: Int, _ direction: Int) {
        let target = index + direction
        guard reorderList.indices.contains(target) else { return }
        reorderList.swapAt(index, target)
    }

    private func reorderListView(_ ctx: WorkoutPageContext) -> some View {
        let notes = ExerciseNoteStore(store: store.kvStore)
        let workoutId = ctx.plan.effectiveWorkoutType ?? ""
        let variantId = ctx.plan.effectiveVariantId ?? WorkoutVariant.defaultId
        return VStack(spacing: 8) {
            ForEach(Array(reorderList.enumerated()), id: \.element.id) { index, exercise in
                let note = notes.getExerciseNote(
                    workoutId: workoutId, variantId: variantId, exerciseId: exercise.id, username: username)
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(exercise.name)
                            .font(GampetooFont.font(size: 14, weight: .medium))
                            .foregroundStyle(.white).lineLimit(1)
                        if !note.isEmpty {
                            Text(note)
                                .font(GampetooFont.font(size: 11))
                                .foregroundStyle(GampetooColors.avocadoYellow.opacity(0.8)).lineLimit(1)
                        }
                        if exercise.supersetGroupId != nil {
                            HStack(spacing: 4) {
                                Image(systemName: "bolt").font(.system(size: 10, weight: .semibold))
                                Text("سوپرست").font(GampetooFont.font(size: 10, weight: .semibold))
                            }
                            .foregroundStyle(GampetooColors.avocadoYellow)
                            .padding(.top, 2)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    HStack(spacing: 4) {
                        reorderArrow("chevron.up", disabled: index == 0) { moveReorderItem(index, -1) }
                        reorderArrow("chevron.down", disabled: index == reorderList.count - 1) { moveReorderItem(index, 1) }
                    }
                }
                .padding(12)
                .gampetooGlassChip(cornerRadius: 12)
            }
        }
    }

    private func reorderArrow(_ systemName: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .gampetooGlassChip(cornerRadius: 8)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.3 : 1)
    }

    private func reorderButtons(_ ctx: WorkoutPageContext) -> some View {
        HStack(spacing: 12) {
            Button { reorderMode = false } label: {
                Text("انصراف")
                    .font(GampetooFont.font(size: 14, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .gampetooGlassChip(cornerRadius: 16)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button { saveReorder(ctx) } label: {
                Text("ذخیره ترتیب")
                    .font(GampetooFont.font(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .gampetooGlassAction(cornerRadius: 16)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private func saveReorder(_ ctx: WorkoutPageContext) {
        if let key = ctx.orderKey {
            store.workoutEngine.setExerciseOrder(reorderList.map(\.id), orderKey: key, username: username)
            GampetooWatchContext.push(store: store)
        }
        reorderMode = false
        tick += 1
    }

    // MARK: - Actions

    private func toggle(_ exercise: Exercise) {
        store.toggleExercise(exercise.id)
        tick += 1
        pushExternalContexts()
    }

    private func setLogged(_ exercise: Exercise, completed: Int, total: Int, ctx: WorkoutPageContext) {
        let seconds = store.nutritionEngine.getAppSettings(username: username).restSeconds
        RestTimerController.shared.start(
            exerciseId: exercise.id, exerciseName: exercise.name, seconds: seconds,
            context: .init(
                workoutTitle: ctx.workout?.title ?? "تمرین امروز", completedSets: completed, totalSets: total,
                completedExercises: ctx.exercises.filter { ctx.checkedIds.contains($0.id) }.count,
                totalExercises: ctx.exercises.count))
        pushExternalContexts()
    }

    private func finishWalk(_ calories: Int?) {
        walkConfirmOpen = false
        WorkoutCompletionService.finishWalk(store: store, calories: calories)
        RestTimerController.shared.endAll()
        tick += 1
        pushExternalContexts()
    }

    private func forgotConfirmed() {
        reorderMode = false
        changingPlan = false
        tick += 1
        pushExternalContexts()
    }

    // MARK: - Overlays

    private var completeSheet: some View {
        let ctx = confirmOpen ? makeContext() : nil
        let checked = ctx?.exercises.filter { ctx?.checkedIds.contains($0.id) == true } ?? []
        let calories = ctx.map {
            WorkoutCompletionService.estimateCheckedCalories(store: store, exercises: $0.exercises, checkedIds: $0.checkedIds)
        } ?? 0
        return WorkoutCompleteSheet(
            isPresented: $confirmOpen,
            workoutTitle: ctx?.workout?.title ?? "",
            exercises: checked.count,
            sets: checked.reduce(0) { $0 + $1.sets },
            calories: calories,
            addToActivity: $addCaloriesToActivity,
            onCancel: { confirmOpen = false; resetKey += 1 },
            onConfirm: {
                confirmOpen = false
                guard let ctx else { return }
                WorkoutCompletionService.completeWorkout(
                    store: store, plan: ctx.plan, workoutTitle: ctx.workout?.title ?? "",
                    checkedCalories: calories, addToActivity: addCaloriesToActivity)
                RestTimerController.shared.endAll()
                tick += 1
                pushExternalContexts()
            })
    }

    private var editChoiceOverlay: some View {
        Color.clear
            .allowsHitTesting(false)
            .gampetooModal(isPresented: $editChoiceOpen) {
                let ctx = makeContext()
                VStack(spacing: 12) {
                    Text("ویرایش تمرین امروز")
                        .font(GampetooFont.font(size: 18, weight: .bold))
                        .foregroundStyle(.white)

                    TrainingPrimaryButton(title: "تغییر ترتیب") {
                        editChoiceOpen = false
                        reorderList = ctx.ordered
                        reorderMode = true
                    }
                    editChoiceButton("تغییر تمرین‌ها و ست‌ها") {
                        editChoiceOpen = false
                        if let type = ctx.plan.workoutType { onOpenWorkoutLibrary(type) }
                    }
                    if ctx.plan.canChangePlan {
                        editChoiceButton("تغییر پلن امروز") {
                            editChoiceOpen = false
                            store.workoutEngine.setSelectedVariant(nil, username: username)
                            changingPlan = true
                            tick += 1
                        }
                    }
                    TrainingGhostButton(title: "بستن") { editChoiceOpen = false }
                }
            }
    }

    private func editChoiceButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(GampetooFont.font(size: 16, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .gampetooSelectorPill(cornerRadius: 16)
                .contentShape(Rectangle())
        }
        .buttonStyle(GampetooPressScaleStyle())
    }
}

/// Re-renders an exercise card each second while a rest timer applies to it, so the in-card rest chip counts down.
/// The `TimelineView` is always present (only its period changes) so the card keeps its identity and local state.
private struct RestAwareCard<Card: View>: View {
    let exerciseId: String
    @ViewBuilder let card: (Int?) -> Card

    var body: some View {
        let controller = RestTimerController.shared
        let active = controller.timer(forExercise: exerciseId) != nil
        TimelineView(.periodic(from: .now, by: active ? 1 : 3600)) { ctx in
            card(controller.timer(forExercise: exerciseId, now: ctx.date)?.secondsLeft(now: ctx.date))
        }
    }
}
