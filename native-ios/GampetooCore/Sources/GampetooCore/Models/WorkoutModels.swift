import Foundation

public enum ExerciseMechanic: String, Codable, Sendable, Hashable {
    case compound = "Compound"
    case isolation = "Isolation"
}

public enum ExerciseUnit: String, Codable, Sendable, Hashable {
    case reps
    case seconds
    case minutes
}

public struct Exercise: Codable, Sendable, Identifiable, Equatable {
    public var id: String
    public var name: String
    public var nameEn: String?
    public var aliases: [String]?
    public var sets: Int
    public var unit: ExerciseUnit?
    public var reps: Int
    public var repsPerSet: [Int]?
    public var enabled: Bool
    public var metValue: Double
    public var description: String?
    public var primaryMuscle: String?
    public var secondaryMuscles: [String]?
    public var equipment: String?
    public var mechanic: ExerciseMechanic?
    public var supersetGroupId: String?

    public init(
        id: String,
        name: String,
        nameEn: String? = nil,
        aliases: [String]? = nil,
        sets: Int,
        unit: ExerciseUnit? = nil,
        reps: Int,
        repsPerSet: [Int]? = nil,
        enabled: Bool,
        metValue: Double,
        description: String? = nil,
        primaryMuscle: String? = nil,
        secondaryMuscles: [String]? = nil,
        equipment: String? = nil,
        mechanic: ExerciseMechanic? = nil,
        supersetGroupId: String? = nil
    ) {
        self.id = id
        self.name = name
        self.nameEn = nameEn
        self.aliases = aliases
        self.sets = sets
        self.unit = unit
        self.reps = reps
        self.repsPerSet = repsPerSet
        self.enabled = enabled
        self.metValue = metValue
        self.description = description
        self.primaryMuscle = primaryMuscle
        self.secondaryMuscles = secondaryMuscles
        self.equipment = equipment
        self.mechanic = mechanic
        self.supersetGroupId = supersetGroupId
    }
}

public struct ExerciseGroup: Codable, Sendable, Identifiable, Equatable {
    public var id: String
    public var title: String
    public var exercises: [Exercise]

    public init(id: String, title: String, exercises: [Exercise]) {
        self.id = id
        self.title = title
        self.exercises = exercises
    }
}

public struct WorkoutDefinition: Codable, Sendable, Identifiable, Equatable {
    public var id: String
    public var title: String
    public var groups: [ExerciseGroup]

    public init(id: String, title: String, groups: [ExerciseGroup]) {
        self.id = id
        self.title = title
        self.groups = groups
    }
}

public struct ExerciseOverride: Codable, Sendable, Equatable {
    public var sets: Int?
    public var reps: Int?
    public var enabled: Bool?
    public var repsPerSet: [Int]?
    public var supersetGroupId: String?

    public init(sets: Int? = nil, reps: Int? = nil, enabled: Bool? = nil, repsPerSet: [Int]? = nil, supersetGroupId: String? = nil) {
        self.sets = sets
        self.reps = reps
        self.enabled = enabled
        self.repsPerSet = repsPerSet
        self.supersetGroupId = supersetGroupId
    }
}

public struct WorkoutVariant: Codable, Sendable, Identifiable, Equatable {
    public static let defaultId = "default"

    public var id: String
    public var workoutType: String
    public var name: String
    public var groups: [ExerciseGroup]

    public init(id: String, workoutType: String, name: String, groups: [ExerciseGroup]) {
        self.id = id
        self.workoutType = workoutType
        self.name = name
        self.groups = groups
    }
}

public struct WarmupExercise: Codable, Sendable, Identifiable, Equatable {
    public var id: String
    public var name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

public struct WarmupGroup: Codable, Sendable, Identifiable, Equatable {
    public var id: String
    public var title: String
    public var enabled: Bool
    public var exercises: [WarmupExercise]

    public init(id: String, title: String, enabled: Bool, exercises: [WarmupExercise]) {
        self.id = id
        self.title = title
        self.enabled = enabled
        self.exercises = exercises
    }
}

public struct SpecializedWarmup: Codable, Sendable, Equatable {
    public var workoutType: String
    public var title: String
    public var groups: [WarmupGroup]

    public init(workoutType: String, title: String, groups: [WarmupGroup]) {
        self.workoutType = workoutType
        self.title = title
        self.groups = groups
    }
}

public struct WorkoutTaxonomyNode: Codable, Sendable, Identifiable, Equatable {
    public var kind: String // "branch" | "leaf"
    public var id: String
    public var title: String
    public var icon: String
    public var workoutId: String?
    public var children: [WorkoutTaxonomyNode]?

    public var isLeaf: Bool { kind == "leaf" }
}

public struct SessionState: Codable, Sendable, Equatable {
    public var completed: Bool
    public var lastDate: String
    public var checkedExercises: [String]
    public var selectedVariantId: String?

    public init(
        completed: Bool = false,
        lastDate: String,
        checkedExercises: [String] = [],
        selectedVariantId: String? = nil
    ) {
        self.completed = completed
        self.lastDate = lastDate
        self.checkedExercises = checkedExercises
        self.selectedVariantId = selectedVariantId
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.completed = (try? container.decode(Bool.self, forKey: .completed)) ?? false
        self.lastDate = (try? container.decode(String.self, forKey: .lastDate)) ?? ""
        self.checkedExercises = (try? container.decode([String].self, forKey: .checkedExercises)) ?? []
        self.selectedVariantId = try? container.decodeIfPresent(String.self, forKey: .selectedVariantId)
    }
}

public struct SetEntry: Codable, Sendable, Identifiable, Equatable {
    public var id: String
    public var weight: Double
    public var reps: Int
    public var confirmed: Bool

    public init(id: String, weight: Double, reps: Int, confirmed: Bool) {
        self.id = id
        self.weight = weight
        self.reps = reps
        self.confirmed = confirmed
    }
}

public struct ExerciseSessionEntry: Codable, Sendable, Equatable {
    public var date: String
    public var sets: [SetEntry]

    public init(date: String, sets: [SetEntry]) {
        self.date = date
        self.sets = sets
    }
}

public struct WorkoutCompletionEntry: Codable, Sendable, Equatable {
    public var date: String
    public var workoutId: String?
    public var variantId: String?
    public var title: String?
    public var variantName: String?

    public init(
        date: String,
        workoutId: String? = nil,
        variantId: String? = nil,
        title: String? = nil,
        variantName: String? = nil
    ) {
        self.date = date
        self.workoutId = workoutId
        self.variantId = variantId
        self.title = title
        self.variantName = variantName
    }

    public init(from decoder: Decoder) throws {
        // Supports both legacy plain date strings and object entries.
        if let single = try? decoder.singleValueContainer(),
           let dateStr = try? single.decode(String.self) {
            self.date = dateStr
            self.workoutId = nil
            self.variantId = nil
            self.title = nil
            self.variantName = nil
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.date = try container.decode(String.self, forKey: .date)
        self.workoutId = try container.decodeIfPresent(String.self, forKey: .workoutId)
        self.variantId = try container.decodeIfPresent(String.self, forKey: .variantId)
        self.title = try container.decodeIfPresent(String.self, forKey: .title)
        self.variantName = try container.decodeIfPresent(String.self, forKey: .variantName)
    }
}

public struct ResolvedTodaysWorkout: Sendable, Equatable {
    public var title: String
    public var activity: String // "workout" | "rest"
    public var workoutType: String?
    public var variantId: String?
    public var availableVariantIds: [String]
    public var completed: Bool
    public var exercises: [Exercise]
    public var checkedIds: Set<String>
}
