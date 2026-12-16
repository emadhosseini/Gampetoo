import Foundation

// MARK: - Default plan names (workoutLibraryStore.getDefaultPlanName & co.)

/// Port of the `emad-default-plan-names` helpers in `workoutLibraryStore.ts`.
public final class WorkoutPlanNames: @unchecked Sendable {
    /// `DEFAULT_PLAN_NAME_FALLBACK`.
    public static let fallbackName = "برنامه پیش‌فرض"

    private let store: KeyValueStore
    private let onUserMutation: (String, String) -> Void

    public init(store: KeyValueStore, onUserMutation: @escaping (String, String) -> Void = { _, _ in }) {
        self.store = store
        self.onUserMutation = onUserMutation
    }

    private func read(username: String) -> [String: String] {
        guard let raw = store.get(SyncKeys.scoped(SyncKeys.defaultPlanNames, username: username)),
              let data = raw.data(using: .utf8),
              let map = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        return map
    }

    public func defaultPlanName(workoutId: String, username: String) -> String {
        read(username: username)[workoutId] ?? Self.fallbackName
    }

    /// Whether the user actually renamed the default plan (so a label is worth showing).
    public func hasCustomDefaultPlanName(workoutId: String, username: String) -> Bool {
        read(username: username)[workoutId] != nil
    }

    public func setDefaultPlanName(workoutId: String, name: String, username: String) {
        var map = read(username: username)
        map[workoutId] = name
        guard let data = try? JSONEncoder().encode(map), let str = String(data: data, encoding: .utf8) else { return }
        store.set(SyncKeys.scoped(SyncKeys.defaultPlanNames, username: username), value: str)
        onUserMutation(username, SyncKeys.defaultPlanNames)
    }
}

// MARK: - Today's plan resolution (WorkoutPage.tsx lines 238-327)

/// Everything `WorkoutPage` derives about *which* workout/plan today is, as plain data.
public struct TodayPlan: Sendable, Equatable {
    public var day: WorkoutDay
    /// `getCurrentWorkoutType()` — the program day's workout id.
    public var workoutType: String?
    public var isWorkout: Bool
    public var sessionCompleted: Bool
    public var selectedVariantId: String?
    /// Assigned (calendar) plans that still resolve.
    public var assignedVariantIds: [String]
    /// What today can be run as: the assigned plans, or every plan the library has when none were assigned.
    public var choosableVariantIds: [String]
    /// Every plan the workout could run as (`default` + library variants), assigned or not.
    public var allPlanIds: [String]
    public var needsVariantChoice: Bool
    public var canChangePlan: Bool
    /// `nil` while a choice is still pending.
    public var resolvedVariantId: String?
    /// What today was actually finished as (history wins over the mutable program).
    public var todaysRecord: WorkoutCompletionEntry?
    public var effectiveWorkoutType: String?
    public var effectiveVariantId: String?
    /// Small label under the workout title; `nil` for the un-renamed default plan.
    public var resolvedVariantName: String?

    /// `isWorkout && !completed && (changingPlan || resolvedVariantId == nil)` plus options present.
    public func showChooser(changingPlan: Bool) -> Bool {
        isWorkout && !sessionCompleted && (changingPlan || resolvedVariantId == nil)
            && !chooserOptions(changingPlan: changingPlan).isEmpty
    }

    public func chooserOptions(changingPlan: Bool) -> [String] {
        changingPlan ? allPlanIds : choosableVariantIds
    }
}

/// Port of the plan-resolution block of `WorkoutPage.tsx`. Pure reads over the engines.
public final class TodayPlanResolver: @unchecked Sendable {
    private let programEngine: ProgramEngine
    private let workoutEngine: WorkoutEngine
    private let names: WorkoutPlanNames

    public init(programEngine: ProgramEngine, workoutEngine: WorkoutEngine, names: WorkoutPlanNames) {
        self.programEngine = programEngine
        self.workoutEngine = workoutEngine
        self.names = names
    }

    public func resolve(username: String, todayISO: String = DateUtility.todayLocalISO()) -> TodayPlan {
        let day = programEngine.programDay(username: username, todayISO: todayISO)
        let session = workoutEngine.getSession(username: username, todayISO: todayISO)
        let workoutType = day.workoutId

        let assigned = programEngine.resolvableVariantIds(
            assignedVariantIds: day.assignedVariantIds,
            variantExists: { self.workoutEngine.getVariant(id: $0, username: username) != nil })
        let libraryIds = workoutType.map { workoutEngine.getVariants(for: $0, username: username).map(\.id) } ?? []
        let choosable: [String] = !assigned.isEmpty
            ? assigned
            : (!libraryIds.isEmpty ? [WorkoutVariant.defaultId] + libraryIds : [])
        let allPlanIds: [String] = !libraryIds.isEmpty ? [WorkoutVariant.defaultId] + libraryIds : []

        let needsChoice = choosable.count > 1
        let canChange = allPlanIds.count > 1

        let explicitPick: String? = session.selectedVariantId.flatMap { allPlanIds.contains($0) ? $0 : nil }
        let resolved: String? = explicitPick ?? (needsChoice ? nil : choosable.first)

        let record = session.completed
            ? workoutEngine.getCompletionFor(dateISO: todayISO, username: username) : nil
        let effectiveType = record?.workoutId ?? workoutType
        let effectiveVariant = record != nil ? record?.variantId : resolved

        let variantName: String?
        if let record {
            variantName = record.variantName
        } else if resolved == WorkoutVariant.defaultId {
            if let workoutType, names.hasCustomDefaultPlanName(workoutId: workoutType, username: username) {
                variantName = names.defaultPlanName(workoutId: workoutType, username: username)
            } else {
                variantName = nil
            }
        } else if let resolved {
            variantName = workoutEngine.getVariant(id: resolved, username: username)?.name
        } else {
            variantName = nil
        }

        return TodayPlan(
            day: day, workoutType: workoutType, isWorkout: day.activity == .workout,
            sessionCompleted: session.completed, selectedVariantId: session.selectedVariantId,
            assignedVariantIds: assigned, choosableVariantIds: choosable, allPlanIds: allPlanIds,
            needsVariantChoice: needsChoice, canChangePlan: canChange, resolvedVariantId: resolved,
            todaysRecord: record, effectiveWorkoutType: effectiveType, effectiveVariantId: effectiveVariant,
            resolvedVariantName: variantName)
    }

    /// Label on the chooser buttons: the (renamable) default plan reads its own name.
    public func planLabel(variantId: String, workoutType: String?, username: String) -> String {
        if variantId == WorkoutVariant.defaultId {
            return workoutType.map { names.defaultPlanName(workoutId: $0, username: username) } ?? WorkoutPlanNames.fallbackName
        }
        return workoutEngine.getVariant(id: variantId, username: username)?.name ?? WorkoutPlanNames.fallbackName
    }
}

// MARK: - Weekly schedule (WeeklyScheduleModal.tsx)

public struct WeeklyScheduleRow: Sendable, Equatable, Identifiable {
    public var id: String { iso }
    public var iso: String
    public var dayNumber: String      // Persian digits, in the preferred calendar
    public var weekdayName: String
    public var isToday: Bool
    public var isPast: Bool
    public var started: Bool
    public var isWorkout: Bool
    public var title: String
    public var variantName: String?
    public var done: Bool
    public var missed: Bool
}

/// Builds the 10-day (3 back, 7 ahead) read-only preview rows exactly like the web modal.
public final class WeeklyScheduleBuilder: @unchecked Sendable {
    public static let daysBeforeToday = 3
    public static let daysAfterToday = 7
    static let weekdays = ["یکشنبه", "دوشنبه", "سه‌شنبه", "چهارشنبه", "پنجشنبه", "جمعه", "شنبه"]

    private let programEngine: ProgramEngine
    private let workoutEngine: WorkoutEngine
    private let names: WorkoutPlanNames

    public init(programEngine: ProgramEngine, workoutEngine: WorkoutEngine, names: WorkoutPlanNames) {
        self.programEngine = programEngine
        self.workoutEngine = workoutEngine
        self.names = names
    }

    public static func weekdayName(_ date: Date) -> String {
        let idx = Calendar(identifier: .gregorian).component(.weekday, from: date) - 1
        return weekdays[idx]
    }

    /// `formatDisplayDayNumber` — day-of-month in Persian digits for the preferred calendar.
    public static func displayDayNumber(_ date: Date, calendar pref: CalendarPreference) -> String {
        let cal = Calendar(identifier: pref == .gregorian ? .gregorian : .persian)
        return DateUtility.toPersianDigits(String(cal.component(.day, from: date)))
    }

    public func rows(username: String, now: Date = Date(), calendar: CalendarPreference) -> [WeeklyScheduleRow] {
        let cal = Calendar(identifier: .gregorian)
        let today = cal.startOfDay(for: now)
        let todayISO = DateUtility.toLocalDateString(today)
        let completed = Dictionary(
            workoutEngine.getCompletionEntries(username: username).map { ($0.date, $0) },
            uniquingKeysWith: { _, last in last })
        let session = workoutEngine.getSession(username: username, todayISO: todayISO)

        return (-Self.daysBeforeToday...Self.daysAfterToday).compactMap { offset -> WeeklyScheduleRow? in
            guard let date = cal.date(byAdding: .day, value: offset, to: today) else { return nil }
            let iso = DateUtility.toLocalDateString(date)
            let isToday = iso == todayISO
            let isPast = iso < todayISO
            let started = programEngine.hasProgramStarted(username: username, date: date)
            let day: WorkoutDay? = started ? programEngine.programDay(username: username, date: date, todayISO: todayISO) : nil
            let isWorkout = day?.activity == .workout

            let planName: String? = (isWorkout && day != nil)
                ? Self.resolveVariantName(
                    assigned: day?.assignedVariantIds ?? [], isToday: isToday, workoutId: day?.workoutId,
                    selected: session.selectedVariantId, names: names, engine: workoutEngine, username: username)
                : nil

            let record = completed[iso]
            let done = record != nil
            let missed = isPast && started && !done

            var title: String
            if let t = record?.title, !t.isEmpty { title = t }
            else if !started { title = "شروع نشده" }
            else if isWorkout { title = day?.title ?? "تمرین" }
            else { title = "استراحت" }

            let variant = record?.variantName ?? planName
            return WeeklyScheduleRow(
                iso: iso, dayNumber: Self.displayDayNumber(date, calendar: calendar),
                weekdayName: Self.weekdayName(date), isToday: isToday, isPast: isPast, started: started,
                isWorkout: isWorkout, title: title,
                variantName: (variant?.isEmpty ?? true) ? nil : variant, done: done, missed: missed)
        }
    }

    /// `resolveVariantName`: one assigned plan is deterministic for any day; 2+ only resolve for today
    /// (from the session pick). The default plan only shows once renamed.
    static func resolveVariantName(
        assigned: [String], isToday: Bool, workoutId: String?, selected: String?,
        names: WorkoutPlanNames, engine: WorkoutEngine, username: String
    ) -> String? {
        var variantId: String?
        if assigned.count == 1 { variantId = assigned[0] }
        else if assigned.count > 1 && isToday { variantId = selected }
        guard let variantId else { return nil }
        if variantId == WorkoutVariant.defaultId {
            if let workoutId, names.hasCustomDefaultPlanName(workoutId: workoutId, username: username) {
                return names.defaultPlanName(workoutId: workoutId, username: username)
            }
            return nil
        }
        return engine.getVariant(id: variantId, username: username)?.name
    }
}

// MARK: - Taxonomy browsing + variant assignment (WorkoutPickerModal / VariantAssignModal)

public enum WorkoutTaxonomyBrowser {
    /// `findTaxonomyNode(path)`.
    public static func findNode(path: [String], in roots: [WorkoutTaxonomyNode]) -> WorkoutTaxonomyNode? {
        var node: WorkoutTaxonomyNode?
        var siblings = roots
        for segment in path {
            guard let found = siblings.first(where: { $0.id == segment }) else { return nil }
            node = found
            siblings = found.children ?? []
        }
        return node
    }

    /// `hasSelectableContent`: a leaf counts if its workout has exercises, a branch if any descendant does.
    public static func hasSelectableContent(_ node: WorkoutTaxonomyNode, hasContent: (String) -> Bool) -> Bool {
        if node.isLeaf { return node.workoutId.map(hasContent) ?? false }
        return (node.children ?? []).contains { hasSelectableContent($0, hasContent: hasContent) }
    }
}

public enum VariantAssignSelection {
    /// Initial checked set: the day's assigned plans, or just `default`.
    public static func initial(from assigned: [String]?) -> [String] {
        if let assigned, !assigned.isEmpty { return assigned }
        return [WorkoutVariant.defaultId]
    }

    /// Toggles `id`, but at least one plan always stays assigned.
    public static func toggled(_ selected: [String], id: String) -> [String] {
        let next = selected.contains(id) ? selected.filter { $0 != id } : selected + [id]
        return next.isEmpty ? selected : next
    }
}
