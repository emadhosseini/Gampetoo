import Foundation

/// Pure Swift port of `src/utils/programEngine.ts` with exact cycle-anchor
/// rollover behavior (uncompleted workout days hold across midnight; rest/walk
/// days advance automatically).
public final class ProgramEngine: @unchecked Sendable {
    private let store: KeyValueStore
    private let seedLoader: SeedDataLoader
    private let onUserMutation: (String, String) -> Void

    public init(
        store: KeyValueStore,
        seedLoader: SeedDataLoader = .shared,
        onUserMutation: @escaping (String, String) -> Void = { _, _ in }
    ) {
        self.store = store
        self.seedLoader = seedLoader
        self.onUserMutation = onUserMutation
    }

    public func getPrograms(username: String) -> ProgramsState {
        let key = SyncKeys.scoped(SyncKeys.programs, username: username)
        if let raw = store.get(key),
           let data = raw.data(using: .utf8),
           let decoded = try? JSONDecoder().decode(ProgramsState.self, from: data),
           !decoded.programs.isEmpty {
            return decoded
        }

        let program = seedLoader.makeFreshDefaultProgram()
        let fallback = ProgramsState(activeProgramId: program.id, programs: [program])
        // Derived fallback — do NOT mark as user mutation/dirty.
        writeDerivedPrograms(fallback, username: username)
        return fallback
    }

    public func savePrograms(_ state: ProgramsState, username: String) {
        writeDerivedPrograms(state, username: username)
        onUserMutation(username, SyncKeys.programs)
    }

    public func getActiveProgram(username: String) -> Program {
        let state = getPrograms(username: username)
        if let active = state.programs.first(where: { $0.id == state.activeProgramId }) {
            return active
        }
        return state.programs[0]
    }

    public func updateProgram(_ program: Program, username: String, trackAsUserEdit: Bool = true) {
        var state = getPrograms(username: username)
        if let idx = state.programs.firstIndex(where: { $0.id == program.id }) {
            state.programs[idx] = program
        } else {
            state.programs.append(program)
        }
        if trackAsUserEdit {
            savePrograms(state, username: username)
        } else {
            writeDerivedPrograms(state, username: username)
        }
    }

    public func hasStartDate(username: String) -> Bool {
        let program = getActiveProgram(username: username)
        return !program.startDate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !program.workout.days.isEmpty
    }

    public func hasProgramStarted(username: String, date: Date = Date()) -> Bool {
        let program = getActiveProgram(username: username)
        guard !program.startDate.isEmpty else { return false }
        let targetISO = DateUtility.toLocalDateString(date)
        return targetISO >= program.startDate
    }

    public func daysUntilStart(username: String, date: Date = Date()) -> Int {
        let program = getActiveProgram(username: username)
        guard !program.startDate.isEmpty else { return 0 }
        let targetISO = DateUtility.toLocalDateString(date)
        return max(0, DateUtility.daysBetween(from: targetISO, to: program.startDate))
    }

    public func resolveCycleAnchor(username: String, todayISO: String = DateUtility.todayLocalISO()) -> CycleAnchor {
        let program = getActiveProgram(username: username)
        guard !program.startDate.isEmpty, !program.workout.days.isEmpty else {
            return CycleAnchor(date: todayISO, dayIndex: 0)
        }

        guard let existing = program.cycleAnchor else {
            let bootstrapped = CycleAnchor(
                date: todayISO,
                dayIndex: pureDateDayIndex(program: program, iso: todayISO)
            )
            var updated = program
            updated.cycleAnchor = bootstrapped
            updateProgram(updated, username: username, trackAsUserEdit: false)
            return bootstrapped
        }

        if existing.date == todayISO {
            return existing
        }

        let session = peekSession(username: username)
        let length = program.workout.days.count

        var cursorDate = existing.date
        var cursorIndex = existing.dayIndex
        var completedAtCursor = (session?.lastDate == existing.date) ? (session?.completed ?? false) : false

        while cursorDate < todayISO {
            let idx = ((cursorIndex % length) + length) % length
            let dayType = program.workout.days[idx].activity
            let canAdvance = dayType != .workout || completedAtCursor
            if !canAdvance { break }

            cursorIndex += 1
            cursorDate = DateUtility.addLocalDays(cursorDate, days: 1)
            completedAtCursor = false
        }

        let resolved = CycleAnchor(date: todayISO, dayIndex: cursorIndex)
        var updated = program
        updated.cycleAnchor = resolved
        updateProgram(updated, username: username, trackAsUserEdit: false)
        return resolved
    }

    public func shiftProgramOneDayForward(username: String, todayISO: String = DateUtility.todayLocalISO()) {
        let program = getActiveProgram(username: username)
        guard !program.startDate.isEmpty else { return }
        let anchor = resolveCycleAnchor(username: username, todayISO: todayISO)
        var fresh = getActiveProgram(username: username)
        fresh.cycleAnchor = CycleAnchor(date: anchor.date, dayIndex: anchor.dayIndex + 1)
        updateProgram(fresh, username: username, trackAsUserEdit: true)
    }

    public func programDayIndex(username: String, date: Date = Date(), todayISO: String? = nil) -> Int {
        let program = getActiveProgram(username: username)
        guard !program.startDate.isEmpty else { return 0 }
        let effectiveToday = todayISO ?? DateUtility.todayLocalISO(date)
        let anchor = resolveCycleAnchor(username: username, todayISO: effectiveToday)
        let targetISO = DateUtility.toLocalDateString(date)
        let diff = DateUtility.daysBetween(from: anchor.date, to: targetISO)
        return max(0, anchor.dayIndex + diff)
    }

    public func cycleDayIndex(username: String, date: Date = Date(), todayISO: String? = nil) -> Int {
        let program = getActiveProgram(username: username)
        let count = program.workout.days.count
        guard count > 0 else { return 0 }
        return programDayIndex(username: username, date: date, todayISO: todayISO) % count
    }

    public func programDay(username: String, date: Date = Date(), todayISO: String? = nil) -> WorkoutDay {
        let program = getActiveProgram(username: username)
        guard !program.workout.days.isEmpty else {
            return WorkoutDay(id: "", workoutId: nil, title: "", activity: .walk)
        }
        return program.workout.days[cycleDayIndex(username: username, date: date, todayISO: todayISO)]
    }

    public func mealPlan(username: String, date: Date = Date(), todayISO: String? = nil) -> MealPlan {
        let program = getActiveProgram(username: username)
        let day = programDay(username: username, date: date, todayISO: todayISO)
        return day.activity == .workout ? program.nutrition.workout : program.nutrition.rest
    }

    public func resolvableVariantIds(
        assignedVariantIds: [String]?,
        variantExists: (String) -> Bool
    ) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for id in assignedVariantIds ?? [] {
            if seen.insert(id).inserted && (id == WorkoutVariant.defaultId || variantExists(id)) {
                result.append(id)
            }
        }
        return result
    }

    // MARK: - Private helpers

    private func pureDateDayIndex(program: Program, iso: String) -> Int {
        guard !program.startDate.isEmpty else { return 0 }
        let diff = DateUtility.daysBetween(from: program.startDate, to: iso)
        return max(0, diff + (program.cycleShiftDays ?? 0))
    }

    private func peekSession(username: String) -> (lastDate: String, completed: Bool)? {
        let key = SyncKeys.scoped(SyncKeys.session, username: username)
        guard let raw = store.get(key),
              let data = raw.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(SessionState.self, from: data),
              !decoded.lastDate.isEmpty else {
            return nil
        }
        return (decoded.lastDate, decoded.completed)
    }

    private func writeDerivedPrograms(_ state: ProgramsState, username: String) {
        guard let data = try? JSONEncoder().encode(state),
              let str = String(data: data, encoding: .utf8) else {
            return
        }
        store.set(SyncKeys.scoped(SyncKeys.programs, username: username), value: str)
    }
}
