import Foundation

public enum ActivityType: String, Codable, Sendable, Hashable {
    case workout
    case walk
}

public enum WorkoutType: String, Codable, Sendable, Hashable, CaseIterable {
    case push
    case pull
    case legs
    case upper
    case lower
    case fullBody = "full_body"
    case cardio
    case warmup
    case custom
}

public struct WorkoutDay: Codable, Sendable, Identifiable, Equatable {
    public var id: String
    public var workoutId: String?
    public var title: String
    public var activity: ActivityType
    public var assignedVariantIds: [String]?

    public init(
        id: String,
        workoutId: String?,
        title: String,
        activity: ActivityType,
        assignedVariantIds: [String]? = nil
    ) {
        self.id = id
        self.workoutId = workoutId
        self.title = title
        self.activity = activity
        self.assignedVariantIds = assignedVariantIds
    }
}

public struct WorkoutCycle: Codable, Sendable, Equatable {
    public var days: [WorkoutDay]

    public init(days: [WorkoutDay]) {
        self.days = days
    }
}

public struct ProgramSettings: Codable, Sendable, Equatable {
    public var autoRepeat: Bool

    public init(autoRepeat: Bool = true) {
        self.autoRepeat = autoRepeat
    }
}

public struct CycleAnchor: Codable, Sendable, Equatable {
    public var date: String
    public var dayIndex: Int

    public init(date: String, dayIndex: Int) {
        self.date = date
        self.dayIndex = dayIndex
    }
}

public struct ProgramNutrition: Codable, Sendable, Equatable {
    public var workout: MealPlan
    public var rest: MealPlan

    public init(workout: MealPlan, rest: MealPlan) {
        self.workout = workout
        self.rest = rest
    }
}

public struct Program: Codable, Sendable, Identifiable, Equatable {
    public var id: String
    public var name: String
    public var startDate: String
    public var active: Bool
    public var cycleShiftDays: Int?
    public var cycleAnchor: CycleAnchor?
    public var workout: WorkoutCycle
    public var nutrition: ProgramNutrition
    public var settings: ProgramSettings

    public init(
        id: String,
        name: String,
        startDate: String,
        active: Bool,
        cycleShiftDays: Int? = nil,
        cycleAnchor: CycleAnchor? = nil,
        workout: WorkoutCycle,
        nutrition: ProgramNutrition,
        settings: ProgramSettings = ProgramSettings()
    ) {
        self.id = id
        self.name = name
        self.startDate = startDate
        self.active = active
        self.cycleShiftDays = cycleShiftDays
        self.cycleAnchor = cycleAnchor
        self.workout = workout
        self.nutrition = nutrition
        self.settings = settings
    }
}

public struct ProgramsState: Codable, Sendable, Equatable {
    public var activeProgramId: String
    public var programs: [Program]

    public init(activeProgramId: String, programs: [Program]) {
        self.activeProgramId = activeProgramId
        self.programs = programs
    }
}
