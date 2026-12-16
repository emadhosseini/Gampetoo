import Foundation

/// Combines static workout/warmup libraries with user overrides, extras,
/// custom variants, exercise order, today's session checklist, set logs,
/// and completion history — matching `workoutLibraryStore`, `workoutVariantStore`,
/// `workoutOrderStore`, `sessionEngine`, and `resolveTodaysWorkout` 1:1.
public final class WorkoutEngine: @unchecked Sendable {
    private let store: KeyValueStore
    private let programEngine: ProgramEngine
    private let seedLoader: SeedDataLoader
    private let onUserMutation: (String, String) -> Void

    public init(
        store: KeyValueStore,
        programEngine: ProgramEngine,
        seedLoader: SeedDataLoader = .shared,
        onUserMutation: @escaping (String, String) -> Void = { _, _ in }
    ) {
        self.store = store
        self.programEngine = programEngine
        self.seedLoader = seedLoader
        self.onUserMutation = onUserMutation
    }

    // MARK: - Library + Overrides + Extras + Variants

    public func getLibrary(username: String) -> [WorkoutDefinition] {
        let extras = readJSON([String: [String]].self, baseKey: SyncKeys.workoutExtras, username: username) ?? [:]
        let overrides = readJSON([String: ExerciseOverride].self, baseKey: SyncKeys.workoutLibraryOverrides, username: username) ?? [:]

        let withExtras = applyExtras(to: seedLoader.workoutLibrary, extras: extras)
        return applyOverrides(to: withExtras, overrides: overrides)
    }

    public func getWorkout(id: String, username: String) -> WorkoutDefinition? {
        getLibrary(username: username).first { $0.id == id }
    }

    public func updateExerciseOverride(
        workoutId: String,
        groupId: String,
        exerciseId: String,
        sets: Int? = nil,
        reps: Int? = nil,
        enabled: Bool? = nil,
        username: String
    ) {
        var overrides = readJSON([String: ExerciseOverride].self, baseKey: SyncKeys.workoutLibraryOverrides, username: username) ?? [:]
        let key = "\(workoutId):\(groupId):\(exerciseId)"
        var current = overrides[key] ?? ExerciseOverride()
        if let sets { current.sets = max(1, sets) }
        if let reps { current.reps = max(1, reps) }
        if let enabled { current.enabled = enabled }
        overrides[key] = current
        writeJSON(overrides, baseKey: SyncKeys.workoutLibraryOverrides, username: username)
    }

    public func getVariants(for workoutType: String, username: String) -> [WorkoutVariant] {
        let all = readJSON([WorkoutVariant].self, baseKey: SyncKeys.workoutVariants, username: username) ?? []
        return all.filter { $0.workoutType == workoutType }
    }

    public func getVariant(id: String, username: String) -> WorkoutVariant? {
        let all = readJSON([WorkoutVariant].self, baseKey: SyncKeys.workoutVariants, username: username) ?? []
        return all.first { $0.id == id }
    }

    public func getWorkoutWithVariant(
        workoutType: String,
        variantId: String?,
        username: String
    ) -> WorkoutDefinition? {
        guard var base = getWorkout(id: workoutType, username: username) else { return nil }
        guard let variantId, variantId != WorkoutVariant.defaultId,
              let variant = getVariant(id: variantId, username: username) else {
            return base
        }
        base.groups = variant.groups
        return base
    }

    public func getWarmup(workoutType: String, username: String) -> SpecializedWarmup? {
        guard var warmup = seedLoader.warmupLibrary.first(where: { $0.workoutType == workoutType }) else {
            return nil
        }
        let overrides = readJSON([String: Bool].self, baseKey: SyncKeys.warmupLibraryOverrides, username: username) ?? [:]
        warmup.groups = warmup.groups.map { group in
            var copy = group
            if let enabled = overrides["\(workoutType):\(group.id)"] {
                copy.enabled = enabled
            }
            return copy
        }
        return warmup
    }

    public func applyExerciseOrder(_ exercises: [Exercise], orderKey: String, username: String) -> [Exercise] {
        let orderMap = readJSON([String: [String]].self, baseKey: SyncKeys.workoutExerciseOrder, username: username) ?? [:]
        guard let order = orderMap[orderKey], !order.isEmpty else { return exercises }

        var remaining = Dictionary(uniqueKeysWithValues: exercises.map { ($0.id, $0) })
        var ordered: [Exercise] = []
        for id in order {
            if let ex = remaining.removeValue(forKey: id) {
                ordered.append(ex)
            }
        }
        for ex in exercises where remaining[ex.id] != nil {
            ordered.append(ex)
        }
        return ordered
    }

    /// Port of `setExerciseOrder(orderKey, ids)` (`workoutOrderStore.ts`): persists the user's manual order for
    /// `"workoutType:variantId"` under `emad-workout-exercise-order`.
    public func setExerciseOrder(_ ids: [String], orderKey: String, username: String) {
        var orderMap = readJSON([String: [String]].self, baseKey: SyncKeys.workoutExerciseOrder, username: username) ?? [:]
        orderMap[orderKey] = ids
        writeJSON(orderMap, baseKey: SyncKeys.workoutExerciseOrder, username: username)
    }

    // MARK: - Session & Completion

    public func getSession(username: String, todayISO: String = DateUtility.todayLocalISO()) -> SessionState {
        let saved = readJSON(SessionState.self, baseKey: SyncKeys.session, username: username)
        var session = (saved != nil && saved?.lastDate == todayISO)
            ? saved!
            : SessionState(completed: false, lastDate: todayISO, checkedExercises: [], selectedVariantId: nil)

        if !session.completed && isCompletedOn(dateISO: todayISO, username: username) {
            session.completed = true
        }
        return session
    }

    public func isCompletedOn(dateISO: String, username: String) -> Bool {
        getCompletionEntries(username: username).contains { $0.date == dateISO }
    }

    public func getCompletionFor(dateISO: String, username: String) -> WorkoutCompletionEntry? {
        getCompletionEntries(username: username).first { $0.date == dateISO }
    }

    public func getCompletionEntries(username: String) -> [WorkoutCompletionEntry] {
        readJSON([WorkoutCompletionEntry].self, baseKey: SyncKeys.workoutCompletionLog, username: username) ?? []
    }

    public func toggleExerciseChecked(_ exerciseId: String, username: String, todayISO: String = DateUtility.todayLocalISO()) {
        var session = getSession(username: username, todayISO: todayISO)
        if let idx = session.checkedExercises.firstIndex(of: exerciseId) {
            session.checkedExercises.remove(at: idx)
        } else {
            session.checkedExercises.append(exerciseId)
        }
        writeJSON(session, baseKey: SyncKeys.session, username: username)
    }

    public func setSelectedVariant(_ variantId: String?, username: String, todayISO: String = DateUtility.todayLocalISO()) {
        var session = getSession(username: username, todayISO: todayISO)
        session.selectedVariantId = variantId
        writeJSON(session, baseKey: SyncKeys.session, username: username)
    }

    public func completeTodayActivity(
        workoutId: String? = nil,
        variantId: String? = nil,
        title: String? = nil,
        variantName: String? = nil,
        username: String,
        todayISO: String = DateUtility.todayLocalISO()
    ) {
        var session = getSession(username: username, todayISO: todayISO)
        session.completed = true
        writeJSON(session, baseKey: SyncKeys.session, username: username)

        var entries = getCompletionEntries(username: username)
        let entry = WorkoutCompletionEntry(
            date: todayISO,
            workoutId: workoutId,
            variantId: variantId,
            title: title,
            variantName: variantName
        )
        if let idx = entries.firstIndex(where: { $0.date == todayISO }) {
            entries[idx] = entry
        } else {
            entries.append(entry)
        }
        writeJSON(entries, baseKey: SyncKeys.workoutCompletionLog, username: username)
    }

    // MARK: - Resolve Today's Workout (1:1 with nativeBridge.ts)

    public func resolveTodaysWorkout(
        username: String,
        date: Date = Date(),
        todayISO: String? = nil
    ) -> ResolvedTodaysWorkout {
        let effectiveToday = todayISO ?? DateUtility.todayLocalISO()
        let hasProgram = programEngine.hasStartDate(username: username)
        let day = hasProgram ? programEngine.programDay(username: username, date: date, todayISO: effectiveToday) : nil
        let session = getSession(username: username, todayISO: effectiveToday)
        let workoutType = day?.workoutId
        let todaysRecord = session.completed ? getCompletionFor(dateISO: effectiveToday, username: username) : nil

        var resolvedVariantId: String? = nil
        var availableVariants: [String] = []

        if let day, let workoutType {
            let assigned = programEngine.resolvableVariantIds(
                assignedVariantIds: day.assignedVariantIds,
                variantExists: { self.getVariant(id: $0, username: username) != nil }
            )
            let libraryVariantIds = getVariants(for: workoutType, username: username).map(\.id)
            let choosable: [String] = !assigned.isEmpty
                ? assigned
                : (!libraryVariantIds.isEmpty ? [WorkoutVariant.defaultId] + libraryVariantIds : [])
            availableVariants = choosable
            let allPlanIds = !libraryVariantIds.isEmpty ? [WorkoutVariant.defaultId] + libraryVariantIds : []
            let explicitPick = session.selectedVariantId.flatMap { allPlanIds.contains($0) ? $0 : nil }
            resolvedVariantId = explicitPick ?? choosable.first
        }

        let effectiveWorkoutType = todaysRecord?.workoutId ?? workoutType
        let effectiveVariantId = todaysRecord != nil ? todaysRecord?.variantId : resolvedVariantId

        let workout: WorkoutDefinition? = effectiveWorkoutType.flatMap { type in
            getWorkoutWithVariant(workoutType: type, variantId: effectiveVariantId, username: username)
                ?? getWorkout(id: type, username: username)
        }

        let enabledExercises = (workout?.groups ?? [])
            .flatMap(\.exercises)
            .filter(\.enabled)

        let exercises: [Exercise]
        if let effectiveWorkoutType {
            let orderKey = "\(effectiveWorkoutType):\(effectiveVariantId ?? WorkoutVariant.defaultId)"
            exercises = applyExerciseOrder(enabledExercises, orderKey: orderKey, username: username)
        } else {
            exercises = enabledExercises
        }

        return ResolvedTodaysWorkout(
            title: workout?.title ?? day?.title ?? "برنامه تنظیم نشده",
            activity: day?.activity == .workout ? "workout" : "rest",
            workoutType: effectiveWorkoutType,
            variantId: effectiveVariantId,
            availableVariantIds: availableVariants,
            completed: session.completed,
            exercises: exercises,
            checkedIds: Set(session.checkedExercises)
        )
    }

    // MARK: - Set Logging

    public func getSets(for exerciseId: String, dateISO: String = DateUtility.todayLocalISO(), username: String) -> [SetEntry] {
        let log = readJSON([String: [ExerciseSessionEntry]].self, baseKey: SyncKeys.exerciseSetLog, username: username) ?? [:]
        return log[exerciseId]?.first(where: { $0.date == dateISO })?.sets ?? []
    }

    public func upsertSets(
        for exerciseId: String,
        sets: [SetEntry],
        dateISO: String = DateUtility.todayLocalISO(),
        username: String
    ) {
        var log = readJSON([String: [ExerciseSessionEntry]].self, baseKey: SyncKeys.exerciseSetLog, username: username) ?? [:]
        var sessions = log[exerciseId] ?? []
        if let idx = sessions.firstIndex(where: { $0.date == dateISO }) {
            sessions[idx].sets = sets
        } else {
            sessions.append(ExerciseSessionEntry(date: dateISO, sets: sets))
        }
        log[exerciseId] = sessions
        writeJSON(log, baseKey: SyncKeys.exerciseSetLog, username: username)
    }

    public func searchExercises(query: String, username: String) -> [Exercise] {
        let q = PersianSearch.normalizeFa(query)
        guard !q.isEmpty else { return [] }
        var seen = Set<String>()
        var matches: [Exercise] = []

        for workout in getLibrary(username: username) {
            for group in workout.groups {
                for ex in group.exercises where seen.insert(ex.id).inserted {
                    let hitFa = PersianSearch.matchesWordPrefix(name: ex.name, query: q)
                    let hitEn = ex.nameEn.map { PersianSearch.matchesWordPrefix(name: $0, query: q) } ?? false
                    let hitAlias = (ex.aliases ?? []).contains { PersianSearch.matchesWordPrefix(name: $0, query: q) }
                    if hitFa || hitEn || hitAlias {
                        matches.append(ex)
                    }
                }
            }
        }
        return matches
    }

    // MARK: - Private helpers

    private func applyExtras(to library: [WorkoutDefinition], extras: [String: [String]]) -> [WorkoutDefinition] {
        guard !extras.isEmpty else { return library }

        var canonical: [String: Exercise] = [:]
        for workout in library {
            for group in workout.groups {
                for ex in group.exercises where canonical[ex.id] == nil {
                    canonical[ex.id] = ex
                }
            }
        }

        // `{ ...canonical.get(getBaseExerciseId(id)), id }`: duplicated ids resolve to their base exercise.
        func template(_ id: String) -> Exercise? {
            guard var ex = canonical[SupersetEngine.baseExerciseId(id)] else { return nil }
            ex.id = id
            return ex
        }

        let extraGroupTitles: [String: String] = [
            "chest": "سینه", "back": "پشت", "shoulders": "سرشانه",
            "biceps": "جلو بازو", "triceps": "پشت بازو", "forearms": "ساعد",
            "legs": "پا", "abs": "شکم", "cardio": "هوازی",
        ]

        return library.map { workout in
            let prefix = "\(workout.id):"
            let existingGroupIds = Set(workout.groups.map(\.id))

            let updatedGroups: [ExerciseGroup] = workout.groups.map { group in
                let added = extras["\(prefix)\(group.id)"] ?? []
                guard !added.isEmpty else { return group }
                let present = Set(group.exercises.map(\.id))
                let resolved = added.filter { !present.contains($0) }.compactMap(template)
                return ExerciseGroup(id: group.id, title: group.title, exercises: group.exercises + resolved)
            }

            var allPresentIds = Set(updatedGroups.flatMap(\.exercises).map(\.id))
            var extraGroups: [ExerciseGroup] = []

            for (key, addedIds) in extras where key.hasPrefix(prefix) && !addedIds.isEmpty {
                let groupId = String(key.dropFirst(prefix.count))
                guard !existingGroupIds.contains(groupId) else { continue }
                let resolved = addedIds.filter { !allPresentIds.contains($0) }.compactMap(template)
                guard !resolved.isEmpty else { continue }
                for ex in resolved { allPresentIds.insert(ex.id) }
                extraGroups.append(ExerciseGroup(
                    id: groupId,
                    title: extraGroupTitles[groupId] ?? "سایر حرکات",
                    exercises: resolved
                ))
            }

            return WorkoutDefinition(id: workout.id, title: workout.title, groups: updatedGroups + extraGroups)
        }
    }

    private func applyOverrides(to library: [WorkoutDefinition], overrides: [String: ExerciseOverride]) -> [WorkoutDefinition] {
        guard !overrides.isEmpty else { return library }
        return library.map { workout in
            let groups = workout.groups.map { group in
                let exercises = group.exercises.map { ex -> Exercise in
                    guard let ov = overrides["\(workout.id):\(group.id):\(ex.id)"] else { return ex }
                    var copy = ex
                    if let sets = ov.sets { copy.sets = sets }
                    if let reps = ov.reps { copy.reps = reps }
                    if let enabled = ov.enabled { copy.enabled = enabled }
                    if let rps = ov.repsPerSet { copy.repsPerSet = rps }
                    if let ss = ov.supersetGroupId { copy.supersetGroupId = ss }
                    return copy
                }
                return ExerciseGroup(id: group.id, title: group.title, exercises: exercises)
            }
            return WorkoutDefinition(id: workout.id, title: workout.title, groups: groups)
        }
    }

    private func readJSON<T: Decodable>(_ type: T.Type, baseKey: String, username: String) -> T? {
        guard let raw = store.get(SyncKeys.scoped(baseKey, username: username)),
              let data = raw.data(using: .utf8) else {
            return nil
        }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func writeJSON<T: Encodable>(_ value: T, baseKey: String, username: String) {
        guard let data = try? JSONEncoder().encode(value),
              let str = String(data: data, encoding: .utf8) else {
            return
        }
        store.set(SyncKeys.scoped(baseKey, username: username), value: str)
        onUserMutation(username, baseKey)
    }
}
