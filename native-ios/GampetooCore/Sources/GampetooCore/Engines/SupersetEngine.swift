import Foundation

/// A block on the workout page: a single exercise or a superset of >= 2.
/// Port of `WorkoutDisplayBlock` in `WorkoutPage.tsx`.
public enum WorkoutDisplayBlock: Equatable, Identifiable, Sendable {
    case single(exercise: Exercise, allChecked: Bool)
    case superset(groupId: String, exercises: [Exercise], allChecked: Bool)

    public var id: String {
        switch self {
        case .single(let e, _): return e.id
        case .superset(let g, _, _): return "ss:\(g)"
        }
    }
    public var allChecked: Bool {
        switch self {
        case .single(_, let c), .superset(_, _, let c): return c
        }
    }
}

public struct CanonicalExerciseGroup: Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    public let muscles: [String]
}

/// Pure superset logic: `buildWorkoutDisplayBlocks` (WorkoutPage.tsx), the
/// pair/unlink/cleanup handlers (WorkoutDetailPage.tsx) and the list filtering
/// of `SupersetPickerModal.tsx`. All functions operate on `[ExerciseGroup]`
/// (a plan's groups) and return the new value; persisting is the caller's job.
public enum SupersetEngine {
    // MARK: Canonical muscle groups (workoutLibraryStore.CANONICAL_EXERCISE_GROUPS)

    public static let canonicalGroups: [CanonicalExerciseGroup] = [
        .init(id: "chest", title: "سینه", muscles: ["Chest", "Upper Chest", "Lower Chest"]),
        .init(id: "back", title: "پشت", muscles: ["Lats", "Middle Back", "Lower Back", "Traps"]),
        .init(id: "shoulders", title: "سرشانه", muscles: ["Shoulders", "Front Deltoids", "Side Deltoids", "Rear Deltoids"]),
        .init(id: "biceps", title: "جلو بازو", muscles: ["Biceps"]),
        .init(id: "triceps", title: "پشت بازو", muscles: ["Triceps"]),
        .init(id: "forearms", title: "ساعد", muscles: ["Forearms", "Brachioradialis"]),
        .init(id: "legs", title: "پا", muscles: ["Quads", "Hamstrings", "Glutes", "Calves", "Adductors", "Abductors"]),
        .init(id: "abs", title: "شکم", muscles: ["Abdominals", "Obliques"]),
        .init(id: "cardio", title: "هوازی", muscles: ["Cardio"]),
    ]

    /// `resolveExerciseGroupMeta`.
    public static func resolveGroupMeta(_ exercise: Exercise) -> (id: String, title: String) {
        if let m = exercise.primaryMuscle,
           let g = canonicalGroups.first(where: { $0.muscles.contains(m) }) {
            return (g.id, g.title)
        }
        return ("other", "سایر حرکات")
    }

    // MARK: Duplicate ids (utils/exerciseIdentity.ts)

    public static let duplicateMarker = "__dup_"

    public static func isDuplicateExerciseId(_ id: String) -> Bool { id.contains(duplicateMarker) }

    public static func baseExerciseId(_ id: String) -> String {
        guard let r = id.range(of: duplicateMarker) else { return id }
        return String(id[id.startIndex..<r.lowerBound])
    }

    public static func createDuplicateExerciseId(_ id: String, idGenerator: () -> String = { UUID().uuidString.lowercased() }) -> String {
        let token = String(idGenerator().replacingOccurrences(of: "-", with: "").prefix(8))
        return "\(baseExerciseId(id))\(duplicateMarker)\(token)"
    }

    // MARK: Display blocks (buildWorkoutDisplayBlocks)

    public static func buildDisplayBlocks(ordered: [Exercise], checkedIds: Set<String>) -> [WorkoutDisplayBlock] {
        var counts: [String: Int] = [:]
        for ex in ordered { if let s = ex.supersetGroupId { counts[s, default: 0] += 1 } }
        var emitted = Set<String>()
        var blocks: [WorkoutDisplayBlock] = []
        for ex in ordered {
            if let ss = ex.supersetGroupId, (counts[ss] ?? 0) >= 2 {
                guard emitted.insert(ss).inserted else { continue }
                let members = ordered.filter { $0.supersetGroupId == ss }
                blocks.append(.superset(groupId: ss, exercises: members, allChecked: members.allSatisfy { checkedIds.contains($0.id) }))
            } else {
                blocks.append(.single(exercise: ex, allChecked: checkedIds.contains(ex.id)))
            }
        }
        // Stable partition: unchecked first, then completed (never splits a superset).
        return blocks.filter { !$0.allChecked } + blocks.filter(\.allChecked)
    }

    // MARK: Plan mutations (WorkoutDetailPage handlers)

    /// `getSupersetPartnerNames`.
    public static func partnerNames(of exercise: Exercise, in groups: [ExerciseGroup]) -> [String] {
        guard let ss = exercise.supersetGroupId else { return [] }
        return groups.flatMap(\.exercises)
            .filter { $0.id != exercise.id && $0.enabled && $0.supersetGroupId == ss }
            .map(\.name)
    }

    /// `cleanupOrphanSupersets`: a group id used by fewer than 2 exercises is cleared.
    public static func cleanupOrphans(_ groups: [ExerciseGroup]) -> [ExerciseGroup] {
        var counts: [String: Int] = [:]
        for g in groups { for ex in g.exercises { if let s = ex.supersetGroupId { counts[s, default: 0] += 1 } } }
        return mapExercises(groups) { ex in
            var e = ex
            if let s = e.supersetGroupId, (counts[s] ?? 0) < 2 { e.supersetGroupId = nil }
            return e
        }
    }

    /// `handleUnlinkSuperset`.
    public static func unlink(exerciseId: String, in groups: [ExerciseGroup]) -> [ExerciseGroup] {
        cleanupOrphans(mapExercises(groups) { ex in
            var e = ex
            if e.id == exerciseId { e.supersetGroupId = nil }
            return e
        })
    }

    /// `handlePairExistingSuperset` (merges the target's group into the source's when both differ).
    public static func pairExisting(
        sourceId: String,
        targetId: String,
        in groups: [ExerciseGroup],
        idGenerator: () -> String = { UUID().uuidString.lowercased() }
    ) -> [ExerciseGroup] {
        guard sourceId != targetId else { return groups }
        let flat = groups.flatMap(\.exercises)
        guard let source = flat.first(where: { $0.id == sourceId }),
              let target = flat.first(where: { $0.id == targetId }) else { return groups }
        let groupId = source.supersetGroupId ?? target.supersetGroupId ?? "ss_\(idGenerator().prefix(8))"
        let mergeFrom: String? = (source.supersetGroupId != nil && target.supersetGroupId != nil
            && source.supersetGroupId != target.supersetGroupId) ? target.supersetGroupId : nil
        return mapExercises(groups) { ex in
            guard ex.id == sourceId || ex.id == targetId || (mergeFrom != nil && ex.supersetGroupId == mergeFrom) else { return ex }
            var e = ex
            e.enabled = true
            e.supersetGroupId = groupId
            return e
        }
    }

    /// `handlePairFromCatalogueSuperset`.
    public static func pairFromCatalogue(
        sourceId: String,
        catalogueExercise: Exercise,
        in groups: [ExerciseGroup],
        idGenerator: () -> String = { UUID().uuidString.lowercased() }
    ) -> [ExerciseGroup] {
        let flat = groups.flatMap(\.exercises)
        guard let source = flat.first(where: { $0.id == sourceId }) else { return groups }
        let ssId = source.supersetGroupId ?? "ss_\(idGenerator().prefix(8))"

        if let disabled = flat.first(where: { $0.id == catalogueExercise.id && !$0.enabled && $0.id != sourceId }) {
            return mapExercises(groups) { ex in
                guard ex.id == sourceId || ex.id == disabled.id else { return ex }
                var e = ex; e.enabled = true; e.supersetGroupId = ssId; return e
            }
        }

        let present = flat.contains { $0.id == catalogueExercise.id }
        var added = catalogueExercise
        added.id = present ? createDuplicateExerciseId(catalogueExercise.id, idGenerator: idGenerator) : catalogueExercise.id
        added.enabled = true
        added.supersetGroupId = ssId

        let meta = resolveGroupMeta(catalogueExercise)
        var next = mapExercises(groups) { ex in
            guard ex.id == sourceId else { return ex }
            var e = ex; e.enabled = true; e.supersetGroupId = ssId; return e
        }
        if let idx = next.firstIndex(where: { $0.id == meta.id }) {
            next[idx].exercises.append(added)
        } else {
            next.append(ExerciseGroup(id: meta.id, title: meta.title, exercises: [added]))
        }
        return next
    }

    private static func mapExercises(_ groups: [ExerciseGroup], _ f: (Exercise) -> Exercise) -> [ExerciseGroup] {
        groups.map { ExerciseGroup(id: $0.id, title: $0.title, exercises: $0.exercises.map(f)) }
    }

    // MARK: Picker lists (SupersetPickerModal)

    /// `flattenExercises(getLibrary())`: first occurrence of each id, duplicate-suffixed ids skipped.
    public static func flattenCatalogue(_ library: [WorkoutDefinition]) -> [Exercise] {
        var seen = Set<String>()
        var out: [Exercise] = []
        for w in library { for g in w.groups { for ex in g.exercises {
            if isDuplicateExerciseId(ex.id) { continue }
            if seen.insert(ex.id).inserted { out.append(ex) }
        } } }
        return out
    }

    /// Partners already linked with `source` ("متصل در این سوپرست").
    public static func currentPartners(source: Exercise, planExercises: [Exercise]) -> [Exercise] {
        guard let ss = source.supersetGroupId else { return [] }
        return planExercises.filter { $0.id != source.id && $0.supersetGroupId == ss }
    }

    /// Plan tab list: other plan exercises not already in source's group, filtered by `query`.
    public static func otherPlanExercises(source: Exercise, planExercises: [Exercise], query: String) -> [Exercise] {
        planExercises.filter {
            $0.id != source.id
                && (source.supersetGroupId == nil || $0.supersetGroupId != source.supersetGroupId)
                && matchesSearch($0, query: query)
        }
    }

    /// Catalogue tab list filtered by canonical group id and `query`.
    public static func catalogueResults(catalogue: [Exercise], groupFilter: String?, query: String) -> [Exercise] {
        catalogue.filter { ex in
            if let gf = groupFilter, resolveGroupMeta(ex).id != gf { return false }
            return matchesSearch(ex, query: query)
        }
    }

    // MARK: Search (domain/services/exerciseService.ts matchesSearch)

    static func normalize(_ v: String) -> String {
        v.lowercased()
            .replacingOccurrences(of: "ي", with: "ی")
            .replacingOccurrences(of: "ك", with: "ک")
            .replacingOccurrences(of: "\u{200c}", with: " ")
            .components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
    }

    private static func matchesCandidate(_ candidate: String, _ q: String, _ tokens: [String]) -> Bool {
        let n = normalize(candidate)
        if n.isEmpty { return false }
        if n.contains(q) { return true }
        return tokens.count > 1 && tokens.allSatisfy { n.contains($0) }
    }

    /// Substring/all-tokens match over name, English name and aliases (note: web also
    /// folds a static alias table keyed by base id; that table is not in Core yet).
    public static func matchesSearch(_ exercise: Exercise, query: String) -> Bool {
        let q = normalize(query)
        if q.isEmpty { return true }
        let tokens = q.split(separator: " ").map(String.init)
        if matchesCandidate(exercise.name, q, tokens) { return true }
        if let en = exercise.nameEn, matchesCandidate(en, q, tokens) { return true }
        let aliases = (exercise.aliases ?? []) + ExerciseAliases.aliases(for: baseExerciseId(exercise.id))
        return aliases.contains { matchesCandidate($0, q, tokens) }
    }
}

/// Read access to `emad-exercise-notes` (`"workoutId:variantId:exerciseId" -> note`), port of `getExerciseNote`.
public struct ExerciseNoteReader: Sendable {
    private let store: KeyValueStore
    public init(store: KeyValueStore) { self.store = store }

    public func note(workoutId: String, variantId: String, exerciseId: String, username: String) -> String {
        guard let raw = store.get(SyncKeys.scoped(SyncKeys.exerciseNotes, username: username)),
              let data = raw.data(using: .utf8),
              let map = try? JSONDecoder().decode([String: String].self, from: data) else { return "" }
        return map["\(workoutId):\(variantId):\(exerciseId)"] ?? ""
    }
}
