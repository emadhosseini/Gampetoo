import SwiftUI
import GampetooCore

private enum TrainingSubTab: String, Hashable {
    case workout
    case activity
}

/// Exact iOS counterpart of `DailyProgramPage.tsx` (isNativeIos == true):
/// Top Liquid Glass pill bar ("برنامه تمرینی" / "فعالیت") + smooth 120fps swipeable pages.
public struct TrainingTabView: View {
    @Environment(GampetooStore.self) private var store

    @State private var subTab: TrainingSubTab = .workout
    @State private var expandedExerciseId: String?
    @State private var warmupExpanded = false
    @State private var restRemainingSeconds: Int = 0
    @State private var restTotalSeconds: Int = 90
    @State private var restExerciseName: String = ""
    @State private var restTimerTask: Task<Void, Never>?

    @State private var healthSteps: Int = 0
    @State private var healthActiveCalories: Int = 0
    @State private var healthAvailable: Bool = false

    private let tabs: [LiquidTabItem<TrainingSubTab>] = [
        LiquidTabItem(id: .workout, title: "برنامه تمرینی", systemImage: "dumbbell.fill"),
        LiquidTabItem(id: .activity, title: "فعالیت", systemImage: "figure.run"),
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
                workoutSubView
                    .tag(TrainingSubTab.workout)
                activitySubView
                    .tag(TrainingSubTab.activity)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
        .onDisappear {
            restTimerTask?.cancel()
        }
        .task {
            refreshHealthSummary()
        }
    }

    // MARK: - Workout Plan SubView

    private var workoutSubView: some View {
        ScrollView {
            VStack(spacing: 14) {
                if restRemainingSeconds > 0 {
                    restTimerBanner
                }

                if let resolved = store.todaysWorkout {
                    workoutHeaderCard(resolved)

                    if resolved.activity == "workout",
                       let wType = resolved.workoutType,
                       let warmup = store.workoutEngine.getWarmup(workoutType: wType, username: username) {
                        let enabledGroups = warmup.groups.filter(\.enabled)
                        if !enabledGroups.isEmpty {
                            warmupCard(title: warmup.title, groups: enabledGroups)
                        }
                    }

                    if resolved.activity == "workout" {
                        if resolved.exercises.isEmpty {
                            Text("برای این روز حرکت فعالی انتخاب نشده است.")
                                .font(GampetooFont.font(size: 14, weight: .medium))
                                .foregroundStyle(Color.white.opacity(0.75))
                                .frame(maxWidth: .infinity)
                                .padding(28)
                                .gampetooGlassPanel(cornerRadius: 24)
                        } else {
                            ForEach(resolved.exercises) { exercise in
                                exerciseRowCard(exercise: exercise, checked: resolved.checkedIds.contains(exercise.id))
                            }
                        }
                    } else {
                        restDayCard(completed: resolved.completed)
                    }

                    completeButton(resolved)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 132)
        }
        .refreshable {
            await store.syncNow()
        }
    }

    private func workoutHeaderCard(_ resolved: ResolvedTodaysWorkout) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(resolved.activity == "workout" ? "تمرین امروز" : "روز استراحت")
                        .font(GampetooFont.font(size: 12.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.70))
                    Text(resolved.title)
                        .font(GampetooFont.font(size: 24, weight: .bold))
                        .foregroundStyle(.white)
                }
                Spacer()
                if resolved.activity == "workout" && !resolved.exercises.isEmpty {
                    let doneCount = resolved.exercises.filter { resolved.checkedIds.contains($0.id) }.count
                    Text("\(DateUtility.toPersianDigits("\(doneCount)")) / \(DateUtility.toPersianDigits("\(resolved.exercises.count)"))")
                        .font(GampetooFont.font(size: 14, weight: .bold))
                        .foregroundStyle(GampetooColors.avocadoYellow)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .gampetooGlassChip(cornerRadius: 14)
                }
            }

            if resolved.availableVariantIds.count >= 2, let workoutType = resolved.workoutType {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(resolved.availableVariantIds, id: \.self) { vid in
                            let label: String = vid == WorkoutVariant.defaultId
                                ? "برنامه پیش‌فرض"
                                : (store.workoutEngine.getVariant(id: vid, username: username)?.name ?? "برنامه")
                            let selected = (resolved.variantId ?? WorkoutVariant.defaultId) == vid
                            Button {
                                GampetooHaptics.selection()
                                store.workoutEngine.setSelectedVariant(vid, username: username)
                            } label: {
                                Text(label)
                                    .font(GampetooFont.font(size: 12.5, weight: selected ? .bold : .medium))
                                    .foregroundStyle(selected ? GampetooColors.avocadoYellow : Color.white.opacity(0.8))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .gampetooGlassChip(
                                        cornerRadius: 14,
                                        ringColor: selected ? GampetooColors.avocadoYellow : nil
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .accessibilityIdentifier("variant-picker-\(workoutType)")
            }
        }
        .padding(18)
        .gampetooGlassPanel(cornerRadius: 26)
    }

    private func warmupCard(title: String, groups: [WarmupGroup]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                    warmupExpanded.toggle()
                }
            } label: {
                HStack {
                    Image(systemName: "flame.fill")
                        .foregroundStyle(GampetooColors.avocadoYellow)
                    Text(title)
                        .font(GampetooFont.font(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                    Spacer()
                    Image(systemName: warmupExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.7))
                }
            }
            .buttonStyle(.plain)

            if warmupExpanded {
                ForEach(groups) { group in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(group.title)
                            .font(GampetooFont.font(size: 13, weight: .semibold))
                            .foregroundStyle(GampetooColors.avocadoYellow.opacity(0.9))
                        ForEach(group.exercises) { ex in
                            Text("• \(ex.name)")
                                .font(GampetooFont.font(size: 13, weight: .regular))
                                .foregroundStyle(Color.white.opacity(0.85))
                        }
                    }
                    .padding(.top, 4)
                }
            }
        }
        .padding(16)
        .gampetooGlassPanel(cornerRadius: 22)
    }

    private func exerciseRowCard(exercise: Exercise, checked: Bool) -> some View {
        let isExpanded = expandedExerciseId == exercise.id
        let sets = currentSets(for: exercise)

        return VStack(spacing: 12) {
            HStack(spacing: 12) {
                Button {
                    GampetooHaptics.medium()
                    store.toggleExercise(exercise.id)
                } label: {
                    Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 24, weight: .medium))
                        .foregroundStyle(checked ? GampetooColors.avocadoLime : Color.white.opacity(0.45))
                }
                .buttonStyle(.plain)

                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                        expandedExerciseId = isExpanded ? nil : exercise.id
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(exercise.name)
                            .font(GampetooFont.font(size: 15.5, weight: .bold))
                            .foregroundStyle(checked ? Color.white.opacity(0.60) : .white)
                            .strikethrough(checked, color: Color.white.opacity(0.5))
                        if let en = exercise.nameEn, !en.isEmpty {
                            Text(en)
                                .font(.system(size: 11.5, weight: .regular))
                                .foregroundStyle(Color.white.opacity(0.55))
                        }
                    }
                    Spacer()
                    let unitLabel: String = {
                        switch exercise.unit {
                        case .seconds: return "ثانیه"
                        case .minutes: return "دقیقه"
                        default: return "تکرار"
                        }
                    }()
                    Text("\(DateUtility.toPersianDigits("\(exercise.sets)"))×\(DateUtility.toPersianDigits("\(exercise.reps)")) \(unitLabel)")
                        .font(GampetooFont.font(size: 12.5, weight: .semibold))
                        .foregroundStyle(GampetooColors.avocadoYellow)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .gampetooGlassChip(cornerRadius: 12)
                }
                .buttonStyle(.plain)
            }

            if isExpanded {
                VStack(spacing: 8) {
                    ForEach(Array(sets.enumerated()), id: \.element.id) { idx, entry in
                        setRow(exercise: exercise, sets: sets, index: idx, entry: entry)
                    }

                    Button {
                        GampetooHaptics.light()
                        var next = sets
                        let last = next.last
                        next.append(SetEntry(
                            id: UUID().uuidString.lowercased(),
                            weight: last?.weight ?? 0,
                            reps: last?.reps ?? exercise.reps,
                            confirmed: false
                        ))
                        store.workoutEngine.upsertSets(for: exercise.id, sets: next, username: username)
                    } label: {
                        Label("افزودن ست", systemImage: "plus.circle")
                            .font(GampetooFont.font(size: 13, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.85))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .gampetooGlassChip(cornerRadius: 12)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 4)
            }
        }
        .padding(16)
        .gampetooGlassPanel(cornerRadius: 22)
    }

    private func setRow(exercise: Exercise, sets: [SetEntry], index: Int, entry: SetEntry) -> some View {
        HStack(spacing: 10) {
            Text("ست \(DateUtility.toPersianDigits("\(index + 1)"))")
                .font(GampetooFont.font(size: 12.5, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.75))
                .frame(width: 44, alignment: .leading)

            HStack(spacing: 4) {
                Button("-") {
                    adjustSet(exercise: exercise, sets: sets, index: index, weightDelta: -2.5, repsDelta: 0)
                }
                .frame(width: 26, height: 26)
                .gampetooGlassChip(cornerRadius: 8)
                Text("\(DateUtility.toPersianDigits(String(format: "%g", entry.weight))) kg")
                    .font(GampetooFont.font(size: 13, weight: .bold))
                    .frame(minWidth: 50)
                Button("+") {
                    adjustSet(exercise: exercise, sets: sets, index: index, weightDelta: 2.5, repsDelta: 0)
                }
                .frame(width: 26, height: 26)
                .gampetooGlassChip(cornerRadius: 8)
            }
            .foregroundStyle(.white)

            Spacer()

            HStack(spacing: 4) {
                Button("-") {
                    adjustSet(exercise: exercise, sets: sets, index: index, weightDelta: 0, repsDelta: -1)
                }
                .frame(width: 26, height: 26)
                .gampetooGlassChip(cornerRadius: 8)
                Text("\(DateUtility.toPersianDigits("\(entry.reps)"))")
                    .font(GampetooFont.font(size: 13, weight: .bold))
                    .frame(minWidth: 24)
                Button("+") {
                    adjustSet(exercise: exercise, sets: sets, index: index, weightDelta: 0, repsDelta: 1)
                }
                .frame(width: 26, height: 26)
                .gampetooGlassChip(cornerRadius: 8)
            }
            .foregroundStyle(.white)

            Button {
                var next = sets
                next[index].confirmed.toggle()
                store.workoutEngine.upsertSets(for: exercise.id, sets: next, username: username)
                GampetooHaptics.success()
                if next[index].confirmed {
                    let restSec = store.nutritionEngine.getAppSettings(username: username).restSeconds
                    startRestTimer(seconds: restSec, exerciseName: exercise.name)
                }
            } label: {
                Image(systemName: entry.confirmed ? "checkmark.circle.fill" : "checkmark.circle")
                    .font(.system(size: 22))
                    .foregroundStyle(entry.confirmed ? GampetooColors.avocadoLime : Color.white.opacity(0.45))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .gampetooGlassChip(cornerRadius: 14, ringColor: entry.confirmed ? GampetooColors.avocadoLime : nil)
    }

    private var restTimerBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "timer")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(GampetooColors.avocadoYellow)
            VStack(alignment: .leading, spacing: 2) {
                Text("استراحت — \(restExerciseName)")
                    .font(GampetooFont.font(size: 12.5, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.8))
                let mins = restRemainingSeconds / 60
                let secs = restRemainingSeconds % 60
                Text(DateUtility.toPersianDigits(String(format: "%d:%02d", mins, secs)))
                    .font(GampetooFont.font(size: 20, weight: .bold))
                    .foregroundStyle(GampetooColors.avocadoYellow)
            }
            Spacer()
            Button("+۳۰") {
                restRemainingSeconds += 30
                restTotalSeconds += 30
            }
            .font(GampetooFont.font(size: 13, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .gampetooGlassChip(cornerRadius: 10)

            Button("بستن") {
                restTimerTask?.cancel()
                restRemainingSeconds = 0
            }
            .font(GampetooFont.font(size: 13, weight: .semibold))
            .foregroundStyle(GampetooColors.proteinUnder)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .gampetooGlassChip(cornerRadius: 10)
        }
        .padding(14)
        .gampetooGlassPanel(cornerRadius: 22)
    }

    private func restDayCard(completed: Bool) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "figure.walk")
                .font(.system(size: 44))
                .foregroundStyle(GampetooColors.avocadoYellow)
            Text("امروز روز استراحت و ریکاوری است")
                .font(GampetooFont.font(size: 18, weight: .bold))
                .foregroundStyle(.white)
            Text(completed ? "پیاده‌روی امروز ثبت شد." : "یک پیاده‌روی سبک برای ریکاوری عالیه.")
                .font(GampetooFont.font(size: 13.5, weight: .regular))
                .foregroundStyle(Color.white.opacity(0.78))
        }
        .frame(maxWidth: .infinity)
        .padding(28)
        .gampetooGlassPanel(cornerRadius: 26)
    }

    private func completeButton(_ resolved: ResolvedTodaysWorkout) -> some View {
        Button {
            GampetooHaptics.success()
            store.completeTodaysWorkout()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: resolved.completed ? "checkmark.seal.fill" : "checkmark.circle.fill")
                Text(resolved.completed ? "تمرین امروز تکمیل شد" : (resolved.activity == "workout" ? "تکمیل تمرین امروز" : "تکمیل پیاده‌روی امروز"))
                    .font(GampetooFont.font(size: 16, weight: .bold))
            }
            .foregroundStyle(resolved.completed ? GampetooColors.avocadoLime : GampetooColors.avocadoYellow)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .gampetooGlassAction(cornerRadius: 22)
        }
        .buttonStyle(.plain)
        .disabled(resolved.completed)
    }

    // MARK: - Activity SubView (HealthKit + Water)

    private var activitySubView: some View {
        ScrollView {
            VStack(spacing: 14) {
                HStack(spacing: 14) {
                    GampetooInfoCard(
                        systemImage: "figure.walk",
                        title: "قدم‌های امروز",
                        value: DateUtility.toPersianDigits("\(healthSteps)"),
                        accentColor: GampetooColors.avocadoYellow
                    )
                    GampetooInfoCard(
                        systemImage: "flame.fill",
                        title: "کالری فعال",
                        value: "\(DateUtility.toPersianDigits("\(healthActiveCalories)")) kcal",
                        accentColor: .orange
                    )
                }

                VStack(spacing: 12) {
                    HStack {
                        Image(systemName: "drop.fill")
                            .foregroundStyle(.cyan)
                        Text("آب مصرفی امروز")
                            .font(GampetooFont.font(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                        Spacer()
                        Text("\(DateUtility.toPersianDigits("\(store.todaysWaterGlasses)")) از \(DateUtility.toPersianDigits("\(store.waterGoal)")) لیوان")
                            .font(GampetooFont.font(size: 14, weight: .semibold))
                            .foregroundStyle(.cyan)
                    }
                    HStack(spacing: 12) {
                        Button {
                            GampetooHaptics.light()
                            store.logWater(-1)
                        } label: {
                            Text("−۱ لیوان")
                                .font(GampetooFont.font(size: 14, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .gampetooGlassChip(cornerRadius: 16)
                        }
                        .buttonStyle(.plain)

                        Button {
                            GampetooHaptics.light()
                            store.logWater(1)
                        } label: {
                            Text("+۱ لیوان")
                                .font(GampetooFont.font(size: 14, weight: .bold))
                                .foregroundStyle(GampetooColors.avocadoYellow)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .gampetooGlassAction(cornerRadius: 16)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(18)
                .gampetooGlassPanel(cornerRadius: 24)

                if healthAvailable {
                    Button {
                        GampetooHaptics.light()
                        GampetooHealthManager.shared.requestAuthorization { _, _ in
                            refreshHealthSummary()
                        }
                    } label: {
                        Label("همگام‌سازی با Apple Health", systemImage: "heart.fill")
                            .font(GampetooFont.font(size: 14, weight: .bold))
                            .foregroundStyle(.pink)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .gampetooGlassAction(cornerRadius: 20)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 132)
        }
    }

    // MARK: - Helpers

    private func currentSets(for exercise: Exercise) -> [SetEntry] {
        let existing = store.workoutEngine.getSets(for: exercise.id, username: username)
        if !existing.isEmpty { return existing }
        let count = max(1, exercise.repsPerSet?.count ?? exercise.sets)
        return (0..<count).map { idx in
            SetEntry(
                id: "seed-\(exercise.id)-\(idx)",
                weight: 0,
                reps: exercise.repsPerSet?[idx] ?? exercise.reps,
                confirmed: false
            )
        }
    }

    private func adjustSet(exercise: Exercise, sets: [SetEntry], index: Int, weightDelta: Double, repsDelta: Int) {
        GampetooHaptics.selection()
        var next = sets
        next[index].weight = max(0, next[index].weight + weightDelta)
        next[index].reps = max(1, next[index].reps + repsDelta)
        store.workoutEngine.upsertSets(for: exercise.id, sets: next, username: username)
    }

    private func startRestTimer(seconds: Int, exerciseName: String) {
        restTimerTask?.cancel()
        restTotalSeconds = max(15, seconds)
        restRemainingSeconds = restTotalSeconds
        restExerciseName = exerciseName
        restTimerTask = Task { @MainActor in
            while restRemainingSeconds > 0 && !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled else { break }
                restRemainingSeconds = max(0, restRemainingSeconds - 1)
                if restRemainingSeconds == 0 {
                    GampetooHaptics.success()
                }
            }
        }
    }

    private func refreshHealthSummary() {
        healthAvailable = GampetooHealthManager.shared.isAvailable
        guard healthAvailable else { return }
        GampetooHealthManager.shared.fetchTodaySummary { summary in
            DispatchQueue.main.async {
                healthSteps = (summary["steps"] as? Int) ?? 0
                healthActiveCalories = (summary["activeCalories"] as? Int) ?? 0
            }
        }
    }
}
