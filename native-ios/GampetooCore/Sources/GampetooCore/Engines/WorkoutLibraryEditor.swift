import Foundation

// MARK: - Persian gym aliases (data/workoutLibrary.ts EXERCISE_SEARCH_ALIASES)

/// Alternate Persian gym names keyed by canonical exercise id (`exercise_aliases.json`, exported from the web table).
public enum ExerciseAliases {
    private static let table: [String: [String]] = {
        guard let url = Bundle.module.url(forResource: "exercise_aliases", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let map = try? JSONDecoder().decode([String: [String]].self, from: data) else { return [:] }
        return map
    }()

    /// `getExerciseAliases(exerciseId)`.
    public static func aliases(for baseExerciseId: String) -> [String] { table[baseExerciseId] ?? [] }
}

// MARK: - Pure plan-draft editing (WorkoutDetailPage handlers)

/// One row of the search results above the group list: an exercise of the plan, or one pulled from the catalogue.
public struct WorkoutSearchHit: Equatable, Identifiable, Sendable {
    public var group: ExerciseGroup
    public var exercise: Exercise
    public var fromCatalogue: Bool
    public var id: String { "\(group.id):\(exercise.id)" }
}

/// Pure functions over `[ExerciseGroup]` (the on-screen draft of one plan). Port of the handlers inside
/// `WorkoutDetailPage.tsx`; superset pair/unlink/cleanup live in `SupersetEngine`.
public enum WorkoutDraftEditing {
    /// `updateExercise(groupId, exerciseId, patch)`.
    public static func update(
        _ groups: [ExerciseGroup], groupId: String, exerciseId: String, _ patch: (inout Exercise) -> Void
    ) -> [ExerciseGroup] {
        groups.map { g in
            guard g.id == groupId else { return g }
            var copy = g
            copy.exercises = g.exercises.map { ex in
                guard ex.id == exerciseId else { return ex }
                var e = ex
                patch(&e)
                return e
            }
            return copy
        }
    }

    /// `updateSetCount`: sets >= 1; keeps `repsPerSet` the same length (extend repeats the last target).
    public static func settingSetCount(_ exercise: Exercise, to next: Int) -> Exercise {
        guard next >= 1 else { return exercise }
        var e = exercise
        e.sets = next
        if let rps = exercise.repsPerSet {
            if next > rps.count {
                e.repsPerSet = rps + Array(repeating: rps.last ?? exercise.reps, count: next - rps.count)
            } else {
                e.repsPerSet = Array(rps.prefix(next))
            }
        }
        return e
    }

    /// `togglePyramid`: on seeds one target per set at the flat `reps`; off drops the array.
    public static func togglingPyramid(_ exercise: Exercise) -> Exercise {
        var e = exercise
        if let rps = exercise.repsPerSet, !rps.isEmpty { e.repsPerSet = nil }
        else { e.repsPerSet = Array(repeating: exercise.reps, count: exercise.sets) }
        return e
    }

    /// `updateRepAt(index, value)` (clamped to >= 1).
    public static func settingRep(_ exercise: Exercise, at index: Int, to value: Int) -> Exercise {
        var e = exercise
        var next = exercise.repsPerSet ?? []
        guard next.indices.contains(index) else { return exercise }
        next[index] = max(1, value)
        e.repsPerSet = next
        return e
    }

    public static func isPyramid(_ exercise: Exercise) -> Bool { !(exercise.repsPerSet ?? []).isEmpty }

    /// Reps stepper step: 5 for seconds, else 1.
    public static func repsStep(_ exercise: Exercise) -> Int { exercise.unit == .seconds ? 5 : 1 }

    /// `handleDuplicateExercise`: a fresh enabled copy (no superset) inserted right after the original.
    public static func duplicate(
        _ groups: [ExerciseGroup], groupId: String, exercise: Exercise,
        idGenerator: () -> String = { UUID().uuidString.lowercased() }
    ) -> [ExerciseGroup] {
        var clone = exercise
        clone.id = SupersetEngine.createDuplicateExerciseId(exercise.id, idGenerator: idGenerator)
        clone.enabled = true
        clone.supersetGroupId = nil
        return groups.map { g in
            guard g.id == groupId else { return g }
            var copy = g
            if let idx = g.exercises.firstIndex(where: { $0.id == exercise.id }) {
                copy.exercises.insert(clone, at: idx + 1)
            } else {
                copy.exercises.append(clone)
            }
            return copy
        }
    }

    /// `handleDeleteDuplicateExercise`: removes a `__dup_` copy, drops emptied groups, clears orphan supersets.
    public static func deleteDuplicate(_ groups: [ExerciseGroup], groupId: String, exerciseId: String) -> [ExerciseGroup] {
        guard SupersetEngine.isDuplicateExerciseId(exerciseId) else { return groups }
        let filtered = groups.map { g -> ExerciseGroup in
            guard g.id == groupId else { return g }
            var copy = g
            copy.exercises = g.exercises.filter { $0.id != exerciseId }
            return copy
        }.filter { !$0.exercises.isEmpty }
        return SupersetEngine.cleanupOrphans(filtered)
    }

    /// `handleAddExercise(targetGroupId, exercise, patch, allowDuplicateIfEnabled)`.
    public static func add(
        _ groups: [ExerciseGroup], targetGroupId: String?, exercise: Exercise,
        allowDuplicateIfEnabled: Bool = false,
        patch: (inout Exercise) -> Void = { $0.enabled = true },
        idGenerator: () -> String = { UUID().uuidString.lowercased() }
    ) -> [ExerciseGroup] {
        let existing = groups.flatMap(\.exercises).first { $0.id == exercise.id }
        if let existing, !allowDuplicateIfEnabled || !existing.enabled {
            return groups.map { g in
                var copy = g
                copy.exercises = g.exercises.map { ex in
                    guard ex.id == exercise.id else { return ex }
                    var e = ex
                    patch(&e)
                    return e
                }
                return copy
            }
        }
        let meta = SupersetEngine.resolveGroupMeta(exercise)
        let resolvedGroupId = targetGroupId ?? meta.id
        var next = exercise
        next.id = existing != nil ? SupersetEngine.createDuplicateExerciseId(exercise.id, idGenerator: idGenerator) : exercise.id
        next.enabled = true
        next.supersetGroupId = nil
        patch(&next)
        if let idx = groups.firstIndex(where: { $0.id == resolvedGroupId }) {
            var out = groups
            out[idx].exercises.append(next)
            return out
        }
        return groups + [ExerciseGroup(id: resolvedGroupId, title: meta.title, exercises: [next])]
    }

    /// `blankGroupsFromBase`: a new plan starts with every exercise off.
    public static func blankGroups(from base: [ExerciseGroup]) -> [ExerciseGroup] {
        base.map { g in
            var copy = g
            copy.exercises = g.exercises.map { var e = $0; e.enabled = false; return e }
            return copy
        }
    }

    /// Plan-group exercises ordered for display: enabled first, otherwise stable (`sort(b.enabled - a.enabled)`).
    public static func enabledFirst(_ exercises: [Exercise]) -> [Exercise] {
        exercises.filter(\.enabled) + exercises.filter { !$0.enabled }
    }

    /// `otherMuscleGroups`: catalogue exercises not in the plan, grouped by canonical muscle group.
    public static func otherMuscleGroups(catalogue: [Exercise], presentIds: Set<String>) -> [ExerciseGroup] {
        var byGroup: [String: [Exercise]] = [:]
        var order: [String] = []
        for ex in catalogue where !presentIds.contains(ex.id) {
            let meta = SupersetEngine.resolveGroupMeta(ex)
            if byGroup[meta.id] == nil { order.append(meta.id) }
            byGroup[meta.id, default: []].append(ex)
        }
        var out: [ExerciseGroup] = []
        for meta in SupersetEngine.canonicalGroups {
            if let list = byGroup.removeValue(forKey: meta.id), !list.isEmpty {
                out.append(ExerciseGroup(id: meta.id, title: meta.title, exercises: list))
            }
        }
        for id in order { if let list = byGroup[id], !list.isEmpty { out.append(ExerciseGroup(id: id, title: "سایر حرکات", exercises: list)) } }
        return out
    }

    /// `searchResults`: matches inside the plan first, then (non-warmup) catalogue movements not yet in it.
    public static func searchResults(
        groups: [ExerciseGroup], catalogue: [Exercise], query: String, isWarmupWorkout: Bool
    ) -> [WorkoutSearchHit] {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        let local = groups.flatMap { g in
            g.exercises.filter { SupersetEngine.matchesSearch($0, query: query) }
                .map { WorkoutSearchHit(group: g, exercise: $0, fromCatalogue: false) }
        }
        if isWarmupWorkout { return local }
        let present = Set(groups.flatMap(\.exercises).map(\.id))
        let localIds = Set(local.map(\.exercise.id))
        let extra = catalogue.filter {
            !present.contains($0.id) && !localIds.contains($0.id) && SupersetEngine.matchesSearch($0, query: query)
        }.map { ex -> WorkoutSearchHit in
            let meta = SupersetEngine.resolveGroupMeta(ex)
            var e = ex
            e.enabled = false
            return WorkoutSearchHit(group: ExerciseGroup(id: meta.id, title: meta.title, exercises: []), exercise: e, fromCatalogue: true)
        }
        return local + extra
    }
}

// MARK: - Persistence (workoutLibraryStore + workoutVariantStore writes)

/// Write side of the workout library: `saveWorkoutExercises`, `syncWorkoutExtras`, variants CRUD,
/// "save everything" (`handleSave` of WorkoutDetailPage) and reset.
/// Reads go through `WorkoutEngine.getLibrary/getVariants`.
public final class WorkoutLibraryEditor: @unchecked Sendable {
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

    // MARK: Library overrides / extras

    /// `saveWorkoutExercises`: stores sets/reps/enabled/repsPerSet/supersetGroupId per `workout:group:exercise`.
    public func saveWorkoutExercises(workoutId: String, groups: [ExerciseGroup], username: String) {
        var overrides = read([String: ExerciseOverride].self, SyncKeys.workoutLibraryOverrides, username) ?? [:]
        for g in groups {
            for ex in g.exercises {
                overrides["\(workoutId):\(g.id):\(ex.id)"] = ExerciseOverride(
                    sets: ex.sets, reps: ex.reps, enabled: ex.enabled, repsPerSet: ex.repsPerSet, supersetGroupId: ex.supersetGroupId)
            }
        }
        write(overrides, SyncKeys.workoutLibraryOverrides, username)
    }

    /// `syncWorkoutExtras`: per group, ids that are not in the seed group are the "extras" (added/duplicated);
    /// groups of this workout that vanished are dropped.
    public func syncWorkoutExtras(workoutId: String, groups: [ExerciseGroup], username: String) {
        let seed = seedLoader.workoutLibrary.first { $0.id == workoutId }
        var seedIds: [String: Set<String>] = [:]
        for g in seed?.groups ?? [] { seedIds[g.id] = Set(g.exercises.map(\.id)) }

        var extras = read([String: [String]].self, SyncKeys.workoutExtras, username) ?? [:]
        let prefix = "\(workoutId):"
        var active = Set<String>()
        for g in groups {
            let known = seedIds[g.id] ?? []
            let nonSeed = g.exercises.map(\.id).filter { !known.contains($0) }
            let key = prefix + g.id
            active.insert(key)
            if !nonSeed.isEmpty { extras[key] = nonSeed } else { extras.removeValue(forKey: key) }
        }
        for key in Array(extras.keys) where key.hasPrefix(prefix) && !active.contains(key) { extras.removeValue(forKey: key) }
        write(extras, SyncKeys.workoutExtras, username)
    }

    /// Back to the seed definition of one workout: its overrides, extras, exercise-order entries and
    /// (optionally) default plan name are dropped. Variants are untouched.
    public func resetWorkoutToDefault(workoutId: String, username: String) {
        let prefix = "\(workoutId):"
        if var o = read([String: ExerciseOverride].self, SyncKeys.workoutLibraryOverrides, username) {
            for k in Array(o.keys) where k.hasPrefix(prefix) { o.removeValue(forKey: k) }
            write(o, SyncKeys.workoutLibraryOverrides, username)
        }
        if var e = read([String: [String]].self, SyncKeys.workoutExtras, username) {
            for k in Array(e.keys) where k.hasPrefix(prefix) { e.removeValue(forKey: k) }
            write(e, SyncKeys.workoutExtras, username)
        }
        if var order = read([String: [String]].self, SyncKeys.workoutExerciseOrder, username) {
            order.removeValue(forKey: "\(workoutId):\(WorkoutVariant.defaultId)")
            write(order, SyncKeys.workoutExerciseOrder, username)
        }
        if var names = read([String: String].self, SyncKeys.defaultPlanNames, username) {
            names.removeValue(forKey: workoutId)
            write(names, SyncKeys.defaultPlanNames, username)
        }
    }

    // MARK: Variants

    /// `createVariant`: name trimmed ("بدون نام" when empty), groups deep-copied by value.
    @discardableResult
    public func createVariant(
        workoutType: String, name: String, groups: [ExerciseGroup], username: String,
        idGenerator: () -> String = { UUID().uuidString.lowercased() }
    ) -> WorkoutVariant {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let variant = WorkoutVariant(id: idGenerator(), workoutType: workoutType, name: trimmed.isEmpty ? "بدون نام" : trimmed, groups: groups)
        writeVariants(allVariants(username) + [variant], username)
        return variant
    }

    public func updateVariantGroups(variantId: String, groups: [ExerciseGroup], username: String) {
        writeVariants(allVariants(username).map { v in
            guard v.id == variantId else { return v }
            var c = v; c.groups = groups; return c
        }, username)
    }

    /// `renameVariant`: ignores an empty (after trim) name.
    public func renameVariant(variantId: String, name: String, username: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        writeVariants(allVariants(username).map { v in
            guard v.id == variantId else { return v }
            var c = v; c.name = trimmed; return c
        }, username)
    }

    /// `deleteVariant` + `unassignVariantEverywhere`.
    public func deleteVariant(variantId: String, username: String) {
        writeVariants(allVariants(username).filter { $0.id != variantId }, username)
        unassignVariantEverywhere(variantId, username: username)
    }

    /// `programEngine.unassignVariantEverywhere`.
    public func unassignVariantEverywhere(_ variantId: String, username: String) {
        var state = programEngine.getPrograms(username: username)
        var touched = false
        for pi in state.programs.indices {
            for di in state.programs[pi].workout.days.indices {
                guard let assigned = state.programs[pi].workout.days[di].assignedVariantIds, assigned.contains(variantId) else { continue }
                state.programs[pi].workout.days[di].assignedVariantIds = assigned.filter { $0 != variantId }
                touched = true
            }
        }
        if touched { programEngine.savePrograms(state, username: username) }
    }

    // MARK: handleSave

    public struct PendingPlan: Equatable, Sendable {
        public var id: String
        public var name: String
        public init(id: String, name: String) { self.id = id; self.name = name }
    }

    /// `handleSave` minus warmup: writes every plan that has an unsaved draft. `drafts` is keyed by
    /// `WorkoutVariant.defaultId` (the base workout) or a variant / pending-plan id. Pending plans are created
    /// (with their notes moved from the temp id). Returns `tempId -> realId`.
    @discardableResult
    public func saveDrafts(
        workoutId: String,
        drafts: [String: [ExerciseGroup]],
        existingVariantIds: [String],
        pending: [PendingPlan],
        username: String,
        idGenerator: () -> String = { UUID().uuidString.lowercased() }
    ) -> [String: String] {
        if let base = drafts[WorkoutVariant.defaultId] {
            syncWorkoutExtras(workoutId: workoutId, groups: base, username: username)
            saveWorkoutExercises(workoutId: workoutId, groups: base, username: username)
        }
        for vid in existingVariantIds {
            if let g = drafts[vid] { updateVariantGroups(variantId: vid, groups: g, username: username) }
        }
        var idMap: [String: String] = [:]
        let notes = ExerciseNoteStore(store: store, onUserMutation: onUserMutation)
        for p in pending {
            let created = createVariant(workoutType: workoutId, name: p.name, groups: drafts[p.id] ?? [], username: username, idGenerator: idGenerator)
            idMap[p.id] = created.id
            notes.movePlanNotes(workoutId: workoutId, fromVariantId: p.id, toVariantId: created.id, username: username)
        }
        return idMap
    }

    // MARK: private

    private func allVariants(_ username: String) -> [WorkoutVariant] {
        read([WorkoutVariant].self, SyncKeys.workoutVariants, username) ?? []
    }
    private func writeVariants(_ v: [WorkoutVariant], _ username: String) { write(v, SyncKeys.workoutVariants, username) }

    private func read<T: Decodable>(_ type: T.Type, _ baseKey: String, _ username: String) -> T? {
        guard let raw = store.get(SyncKeys.scoped(baseKey, username: username)), let data = raw.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func write<T: Encodable>(_ value: T, _ baseKey: String, _ username: String) {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        guard let data = try? enc.encode(value), let str = String(data: data, encoding: .utf8) else { return }
        store.set(SyncKeys.scoped(baseKey, username: username), value: str)
        onUserMutation(username, baseKey)
    }
}

// MARK: - Warmup draft helpers

public enum WarmupDraftEditing {
    /// `toggleWarmupGroup`.
    public static func toggled(_ groups: [WarmupGroup], id: String) -> [WarmupGroup] {
        groups.map { g in
            guard g.id == id else { return g }
            var c = g; c.enabled.toggle(); return c
        }
    }

    /// `saveWarmupGroups(workoutType, groups)` through the engine.
    public static func save(_ groups: [WarmupGroup], workoutType: String, engine: WarmupEngine, username: String) {
        engine.saveWarmupGroups(workoutType: workoutType, groups: groups.map { ($0.id, $0.enabled) }, username: username)
    }
}
