import Foundation

// MARK: - Missing ProgramEngine parity (src/utils/programEngine.ts)

public extension ProgramEngine {
    /// `addProgram`.
    func addProgram(_ program: Program, username: String) {
        var state = getPrograms(username: username)
        state.programs.append(program)
        savePrograms(state, username: username)
    }

    /// `setActiveProgram`: flips `active` on every program.
    func setActiveProgram(id: String, username: String) {
        var state = getPrograms(username: username)
        state.activeProgramId = id
        state.programs = state.programs.map { var p = $0; p.active = (p.id == id); return p }
        savePrograms(state, username: username)
    }

    /// `deleteProgram`: falls back to a fresh default program when the last one goes, and re-points the
    /// active id when the active program was deleted.
    func deleteProgram(id: String, username: String) {
        var state = getPrograms(username: username)
        state.programs.removeAll { $0.id == id }
        if state.programs.isEmpty {
            let program = seedLoader.makeFreshDefaultProgram()
            savePrograms(ProgramsState(activeProgramId: program.id, programs: [program]), username: username)
            return
        }
        if !state.programs.contains(where: { $0.id == state.activeProgramId }) {
            state.activeProgramId = state.programs[0].id
            state.programs[0].active = true
        }
        savePrograms(state, username: username)
    }

    /// `setProgramStartDate`: writes only `startDate` on the active program.
    func setProgramStartDate(_ startDate: String, username: String) {
        var program = getActiveProgram(username: username)
        program.startDate = startDate
        updateProgram(program, username: username, trackAsUserEdit: true)
    }

    /// `unassignVariantEverywhere`: drops a deleted plan's id from every day of every program.
    func unassignVariantEverywhere(_ variantId: String, username: String) {
        var state = getPrograms(username: username)
        var touched = false
        for pi in state.programs.indices {
            for di in state.programs[pi].workout.days.indices {
                guard let ids = state.programs[pi].workout.days[di].assignedVariantIds, ids.contains(variantId) else { continue }
                state.programs[pi].workout.days[di].assignedVariantIds = ids.filter { $0 != variantId }
                touched = true
            }
        }
        if touched { savePrograms(state, username: username) }
    }

    /// `cycleDayDates(cycleLength, from)`: the next real date each cycle position lands on, counting from `from`.
    func cycleDayDates(username: String, cycleLength: Int, from: Date = Date()) -> [String] {
        guard cycleLength > 0 else { return [] }
        let todayIndex = cycleDayIndex(username: username, date: from)
        let fromISO = DateUtility.toLocalDateString(from)
        var dates = [String](repeating: "", count: cycleLength)
        for offset in 0..<cycleLength {
            dates[(todayIndex + offset) % cycleLength] = DateUtility.addLocalDays(fromISO, days: offset)
        }
        return dates
    }
}

// MARK: - ProgramBuilderPage logic

/// Pure logic of `ProgramBuilderPage.tsx` (draft editing, plan label, save payload).
public enum ProgramBuilderLogic {
    public static let restTitle = "استراحت"
    public static let noPlanLabel = "حالت برنامه انتخاب نشده"
    public static let manyPlansLabel = "چند حالت انتخاب شده"

    /// Rotated so index 0 IS today (the page's initial `useState` initializer).
    public static func rotatedDays(_ source: [WorkoutDay], cycleDayIndex: Int) -> [WorkoutDay] {
        guard !source.isEmpty else { return [] }
        let offset = cycleDayIndex % source.count
        return source.indices.map { source[(offset + $0) % source.count] }
    }

    /// `updateDayWorkout`: picking a workout (or rest = nil) resets the day's assigned plans.
    public static func updatingDay(_ day: WorkoutDay, workoutId: String?, workoutTitle: String?) -> WorkoutDay {
        var d = day
        d.workoutId = workoutId
        d.activity = workoutId != nil ? .workout : .walk
        d.title = workoutId != nil ? (workoutTitle ?? "") : restTitle
        d.assignedVariantIds = nil
        return d
    }

    /// `addDay`: a new rest day appended at the end.
    public static func newRestDay(id: String = UUID().uuidString.lowercased()) -> WorkoutDay {
        WorkoutDay(id: id, workoutId: nil, title: restTitle, activity: .walk)
    }

    /// Real dates for each draft position: today + index.
    public static func dayDates(count: Int, from: Date = Date()) -> [String] {
        let cal = Calendar(identifier: .gregorian)
        return (0..<max(0, count)).map { i in
            DateUtility.toLocalDateString(cal.date(byAdding: .day, value: i, to: from) ?? from)
        }
    }

    /// An explicit start date on an already-running program asks for confirmation first.
    public static func restartsCycle(isFirstTime: Bool, pickedStartDate: String, programStartDate: String) -> Bool {
        !isFirstTime && !pickedStartDate.isEmpty && pickedStartDate != programStartDate
    }

    /// The label on a day card's plan button.
    /// - Parameters:
    ///   - pickedVariantId: for today only — recorded completion variant, else today's session pick.
    public static func planLabel(
        day: WorkoutDay,
        isToday: Bool,
        pickedVariantId: String?,
        defaultPlanName: (String) -> String,
        variantName: (String) -> String?
    ) -> String {
        let names: [String] = (day.assignedVariantIds ?? []).compactMap { id in
            if id == WorkoutVariant.defaultId { return day.workoutId.map(defaultPlanName) }
            return variantName(id)
        }.filter { !$0.isEmpty }

        var label = names.isEmpty ? noPlanLabel : (names.count == 1 ? names[0] : manyPlansLabel)

        if isToday, let workoutId = day.workoutId, let picked = pickedVariantId, !picked.isEmpty {
            let name = picked == WorkoutVariant.defaultId ? defaultPlanName(workoutId) : variantName(picked)
            if let name, !name.isEmpty { label = name }
        }
        return label
    }

    /// `applySave`'s program payload.
    public static func savedProgram(
        from program: Program,
        days: [WorkoutDay],
        pickedStartDate: String,
        todayISO: String = DateUtility.todayLocalISO()
    ) -> Program {
        var p = program
        p.startDate = !pickedStartDate.isEmpty ? pickedStartDate : (!program.startDate.isEmpty ? program.startDate : todayISO)
        p.cycleShiftDays = !pickedStartDate.isEmpty ? 0 : program.cycleShiftDays
        p.cycleAnchor = !pickedStartDate.isEmpty ? nil : CycleAnchor(date: todayISO, dayIndex: 0)
        p.workout.days = days
        return p
    }

    /// "D MMMM YYYY" in the preferred calendar (StartDateModal's picker / `formatDisplayFull`).
    public static func displayFull(_ iso: String, preference: CalendarPreference) -> String {
        guard let date = DateUtility.isoToLocalDate(iso) else { return iso }
        let f = DateFormatter()
        f.locale = Locale(identifier: "fa_IR")
        f.calendar = Calendar(identifier: preference == .gregorian ? .gregorian : .persian)
        f.dateFormat = "d MMMM yyyy"
        return f.string(from: date)
    }
}

// MARK: - SetupProgramPage logic

public enum AuthSetupLogic {
    public static let minPinLength = SupabaseService.minPinLength
    public static let usernameError = "نام کاربری باید فقط با حروف و اعداد انگلیسی باشد."
    public static let pinMismatchError = "تکرار رمز مطابقت ندارد."

    /// Strips anything that isn't `[A-Za-z0-9._-]` (the page's `onChange` filter).
    public static func sanitizeUsername(_ raw: String) -> String {
        raw.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "_" || $0 == "-") }
    }

    public static func isValidUsername(_ s: String) -> Bool {
        !s.isEmpty && sanitizeUsername(s) == s
    }

    public static func canSubmitLogin(busy: Bool, username: String, pin: String) -> Bool {
        !busy && !username.trimmingCharacters(in: .whitespaces).isEmpty && pin.count >= minPinLength
    }

    public static func canSubmitSignup(busy: Bool, syncEnabled: Bool, name: String, username: String, pin: String, confirmPin: String) -> Bool {
        !busy
            && !name.trimmingCharacters(in: .whitespaces).isEmpty
            && !username.trimmingCharacters(in: .whitespaces).isEmpty
            && (!syncEnabled || (pin.count >= minPinLength && !confirmPin.isEmpty))
    }

    /// Validation done in `submitSignup` before any network call; nil when OK.
    public static func signupValidationError(username: String, pin: String, confirmPin: String, syncEnabled: Bool) -> String? {
        if !isValidUsername(username.trimmingCharacters(in: .whitespaces)) { return usernameError }
        if syncEnabled && pin != confirmPin { return pinMismatchError }
        return nil
    }
}
