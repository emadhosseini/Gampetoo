import Foundation

// Ports of src/domain/services/strengthCalculator.ts, src/utils/strengthStatsEngine.ts and
// src/utils/bodyShapeEngine.ts (+ the read side of bodyMeasurementsEngine `getHistoryFor`).

/// JS `Math.round` (half rounds toward +infinity).
@inline(__always) func jsRound(_ x: Double) -> Double { (x + 0.5).rounded(.down) }

public enum StrengthCategory: String, Sendable, CaseIterable { case upper, lower, core }

public struct StrengthCategoryLog: Sendable, Equatable {
    public var category: StrengthCategory
    public var score: Double
    public init(category: StrengthCategory, score: Double) { self.category = category; self.score = score }
}

public struct RadarStrengthPoint: Sendable, Equatable {
    public var subject: String
    public var a: Int
    public var fullMark: Int
    public var percentage: Int
    public init(subject: String, a: Int, fullMark: Int, percentage: Int) {
        self.subject = subject; self.a = a; self.fullMark = fullMark; self.percentage = percentage
    }
}

public struct StrengthLevelInfo: Sendable, Equatable {
    public var levelName: String
    public var levelEmoji: String
    public var nextLevelName: String?
    public var pointsToNextLevel: Int
    public var levelProgressPercentage: Int
}

public enum StrengthCalculator {
    public static func calculate1RM(weight: Double, reps: Double) -> Double { weight * (1 + reps / 30) }

    public static func calculateIsometricScore(durationSeconds: Double, addedWeightKg: Double) -> Double {
        jsRound(durationSeconds + addedWeightKg)
    }

    public static let fullMark = 150

    static func label(_ c: StrengthCategory) -> String {
        switch c {
        case .upper: return "بالاتنه"
        case .lower: return "پایین‌تنه"
        case .core: return "هسته بدن"
        }
    }

    public static func getOverallStrengthStats(_ logs: [StrengthCategoryLog]) -> [RadarStrengthPoint] {
        [StrengthCategory.upper, .lower, .core].map { category in
            let scores = logs.filter { $0.category == category }.map(\.score)
            let average = scores.isEmpty ? 0 : Int(jsRound(scores.reduce(0, +) / Double(scores.count)))
            let pct = Int(jsRound(Double(min(average, fullMark)) / Double(fullMark) * 100))
            return RadarStrengthPoint(subject: label(category), a: average, fullMark: fullMark, percentage: pct)
        }
    }

    public static func getTotalScore(_ stats: [RadarStrengthPoint]) -> Int { stats.reduce(0) { $0 + $1.a } }
    public static func getMaxPossibleScore(_ stats: [RadarStrengthPoint]) -> Int { stats.reduce(0) { $0 + $1.fullMark } }

    private static let tiers: [(min: Int, name: String, emoji: String)] = [
        (0, "برنزی", "🥉"), (300, "نقره‌ای", "🥈"), (600, "طلایی", "🥇"), (900, "الماس", "💎"),
    ]

    public static func getStrengthLevel(_ totalScore: Int) -> StrengthLevelInfo {
        var current = tiers[0]
        var next: (min: Int, name: String, emoji: String)?
        for i in tiers.indices where totalScore >= tiers[i].min {
            current = tiers[i]
            next = i + 1 < tiers.count ? tiers[i + 1] : nil
        }
        let progress: Int
        if let next {
            progress = Int(jsRound(Double(max(0, totalScore - current.min)) / Double(next.min - current.min) * 100))
        } else { progress = 100 }
        return StrengthLevelInfo(
            levelName: current.name, levelEmoji: current.emoji, nextLevelName: next?.name,
            pointsToNextLevel: next.map { $0.min - totalScore } ?? 0, levelProgressPercentage: progress)
    }

    public static func generateSmartInsight(_ stats: [RadarStrengthPoint]) -> String {
        guard let first = stats.first else {
            return "هنوز داده‌ای برای تحلیل ثبت نشده — چند ست تمرین رو ثبت کن تا تحلیلت آماده بشه!"
        }
        var strongest = first, weakest = first
        for p in stats.dropFirst() { if p.a > strongest.a { strongest = p } }
        for p in stats.dropFirst() { if p.a < weakest.a { weakest = p } }
        if strongest.subject == weakest.subject {
            return "هنوز داده‌ی کافی برای مقایسه‌ی بخش‌های بدنت نیست — با ثبت چند ست دیگه، تحلیل دقیق‌تر می‌شه!"
        }
        return "\(strongest.subject)‌ات این ماه عالی پیشرفت کرده، اما برای تعادل بهتر، باید روی \(weakest.subject) بیشتر تمرکز کنی! 💪"
    }
}

public struct StrengthDashboardData: Sendable, Equatable {
    public var chartData: [RadarStrengthPoint]
    public var totalScore: Int
    public var maxScore: Int
    public var level: StrengthLevelInfo
    public var insight: String

    public init(chartData: [RadarStrengthPoint]) {
        self.chartData = chartData
        totalScore = StrengthCalculator.getTotalScore(chartData)
        maxScore = StrengthCalculator.getMaxPossibleScore(chartData)
        level = StrengthCalculator.getStrengthLevel(totalScore)
        insight = StrengthCalculator.generateSmartInsight(chartData)
    }
}

public enum StrengthStatsEngine {
    private static let upperKeywords = ["سینه", "پشت", "شانه", "سرشانه", "بازو", "ساعد", "بالا تنه", "بالاتنه"]
    private static let lowerKeywords = ["پا", "ران", "پایین تنه", "پایین‌تنه"]
    private static let coreKeywords = ["شکم", "مرکزی", "هسته", "core"]
    private static let upperNameKeywords = upperKeywords + ["بارفیکس", "لت", "قایقی", "نشر", "فیس پول"]
    private static let lowerNameKeywords = lowerKeywords + ["اسکوات", "ددلیفت", "لانج", "هیپ"]
    private static let coreNameKeywords = coreKeywords + ["پلانک", "کرانچ", "کمر"]

    private static func categorize(_ s: String, core: [String], lower: [String], upper: [String]) -> StrengthCategory? {
        if core.contains(where: { s.range(of: $0, options: .literal) != nil }) { return .core }
        if lower.contains(where: { s.range(of: $0, options: .literal) != nil }) { return .lower }
        if upper.contains(where: { s.range(of: $0, options: .literal) != nil }) { return .upper }
        return nil
    }

    private static let muscleCategory: [String: StrengthCategory] = [
        "Chest": .upper, "Upper Chest": .upper, "Lower Chest": .upper, "Shoulders": .upper,
        "Front Deltoids": .upper, "Side Deltoids": .upper, "Rear Deltoids": .upper, "Triceps": .upper,
        "Biceps": .upper, "Forearms": .upper, "Traps": .upper, "Lats": .upper, "Middle Back": .upper,
        "Quads": .lower, "Hamstrings": .lower, "Glutes": .lower, "Calves": .lower, "Adductors": .lower,
        "Abductors": .lower, "Abdominals": .core, "Obliques": .core, "Lower Back": .core,
    ]

    /// baseExerciseId -> (category, unit) in library order, first match wins.
    static func buildExerciseMeta(library: [WorkoutDefinition]) -> [(id: String, category: StrengthCategory, unit: ExerciseUnit)] {
        var seen = Set<String>()
        var out: [(String, StrengthCategory, ExerciseUnit)] = []
        for workout in library {
            for group in workout.groups {
                let groupCategory = categorize(group.title, core: coreKeywords, lower: lowerKeywords, upper: upperKeywords)
                for exercise in group.exercises {
                    let baseId = SupersetEngine.baseExerciseId(exercise.id)
                    if seen.contains(baseId) { continue }
                    let category = exercise.primaryMuscle.flatMap { muscleCategory[$0] }
                        ?? groupCategory
                        ?? categorize(exercise.name, core: coreNameKeywords, lower: lowerNameKeywords, upper: upperNameKeywords)
                    if let category {
                        seen.insert(baseId)
                        out.append((baseId, category, exercise.unit ?? .reps))
                    }
                }
            }
        }
        return out
    }

    public static func getStrengthCategoryLogs(
        library: [WorkoutDefinition], setLog: ExerciseSetLogEngine, username: String
    ) -> [StrengthCategoryLog] {
        var loggedByBase: [String: [String]] = [:]
        for id in setLog.getLoggedExerciseIds(username: username).sorted() {
            loggedByBase[SupersetEngine.baseExerciseId(id), default: []].append(id)
        }
        var logs: [StrengthCategoryLog] = []
        for meta in buildExerciseMeta(library: library) {
            guard let candidates = loggedByBase[meta.id], !candidates.isEmpty else { continue }
            var best: Double?
            for id in candidates {
                let score: Double
                if meta.unit != .reps {
                    guard let pr = setLog.getPersonalRecordByDuration(id, username: username) else { continue }
                    score = StrengthCalculator.calculateIsometricScore(durationSeconds: Double(pr.reps), addedWeightKg: pr.weight)
                } else {
                    guard let pr = setLog.getPersonalRecord(id, username: username) else { continue }
                    score = StrengthCalculator.calculate1RM(weight: pr.weight, reps: Double(pr.reps))
                }
                if best == nil || score > best! { best = score }
            }
            if let best { logs.append(StrengthCategoryLog(category: meta.category, score: best)) }
        }
        return logs
    }

    public static func getStrengthDashboardData(
        library: [WorkoutDefinition], setLog: ExerciseSetLogEngine, username: String
    ) -> StrengthDashboardData {
        StrengthDashboardData(chartData: StrengthCalculator.getOverallStrengthStats(
            getStrengthCategoryLogs(library: library, setLog: setLog, username: username)))
    }
}

// MARK: - Body shape

public enum BodyShapeRegion: String, CaseIterable, Sendable {
    case chest, upperAbdomen, waist, hip, arm, wrist, thigh, calf
}

public typealias BodyShapeValues = [BodyShapeRegion: Double]

public struct BodyShapeWidths: Sendable, Equatable {
    public var shoulder, chest, upperAbdomen, waist, hip, arm, elbow, wrist, thigh, knee, calf, ankle: Double
}

public enum BodyShapeEngine {
    public static let referenceCm: [BodyShapeRegion: Double] = [
        .chest: 100, .upperAbdomen: 85, .waist: 85, .hip: 95, .arm: 30, .wrist: 17, .thigh: 55, .calf: 37,
    ]
    private static let minRatio = 0.6, maxRatio = 1.7

    static func clamp(_ value: Double, _ region: BodyShapeRegion) -> Double {
        let r = referenceCm[region]!
        return max(r * minRatio, min(r * maxRatio, value))
    }

    private struct Entry: Decodable { var date: String; var values: [String: Double]? }

    /// `getHistoryFor(type)`: log order, entries that have a value for the region.
    public static func getHistory(_ region: BodyShapeRegion, store: KeyValueStore, username: String) -> [(date: String, value: Double)] {
        guard let raw = store.get(SyncKeys.scoped(SyncKeys.bodyMeasurements, username: username)),
              let data = raw.data(using: .utf8),
              let entries = try? JSONDecoder().decode([Entry].self, from: data) else { return [] }
        return entries.compactMap { e in e.values?[region.rawValue].map { (e.date, $0) } }
    }

    private static func values(useFirst: Bool, store: KeyValueStore, username: String) -> BodyShapeValues {
        var out: BodyShapeValues = [:]
        for region in BodyShapeRegion.allCases {
            let h = getHistory(region, store: store, username: username)
            if h.isEmpty { out[region] = referenceCm[region]!; continue }
            out[region] = clamp((useFirst ? h.first! : h.last!).value, region)
        }
        return out
    }

    public static func getBodyShapeValues(store: KeyValueStore, username: String) -> BodyShapeValues {
        values(useFirst: false, store: store, username: username)
    }
    public static func getBodyShapeBaselineValues(store: KeyValueStore, username: String) -> BodyShapeValues {
        values(useFirst: true, store: store, username: username)
    }
    public static var referenceValues: BodyShapeValues { referenceCm }

    private static func cylinderWidth(_ c: Double) -> Double { c / Double.pi }
    private static func ellipseWidth(_ c: Double) -> Double { (c / Double.pi) * 1.25 }

    public static func computeBodyShapeWidths(_ v: BodyShapeValues) -> BodyShapeWidths {
        let chest = v[.chest]!, upperAbdomen = v[.upperAbdomen]!, waist = v[.waist]!, hip = v[.hip]!
        let arm = v[.arm]!, wrist = v[.wrist]!, thigh = v[.thigh]!, calf = v[.calf]!
        let kneeCm = calf + 0.15 * (thigh - calf)
        let ankleCm = calf * 0.68
        let elbowCm = (arm + wrist) / 2
        let shoulderWidthCm = ellipseWidth(chest) + cylinderWidth(arm)
        return BodyShapeWidths(
            shoulder: shoulderWidthCm / 2, chest: ellipseWidth(chest) / 2,
            upperAbdomen: ellipseWidth(upperAbdomen) / 2, waist: ellipseWidth(waist) / 2,
            hip: ellipseWidth(hip) / 2, arm: cylinderWidth(arm) / 2, elbow: cylinderWidth(elbowCm) / 2,
            wrist: cylinderWidth(wrist) / 2, thigh: cylinderWidth(thigh) / 2, knee: cylinderWidth(kneeCm) / 2,
            calf: cylinderWidth(calf) / 2, ankle: cylinderWidth(ankleCm) / 2)
    }

    // MARK: Silhouette geometry (BodySilhouette.tsx), viewBox 440 x 480

    public static let viewBoxWidth = 440.0, viewBoxHeight = 480.0
    public static let headCenter = (x: 220.0, y: 38.0), headRadius = 25.0

    private static let cx = 220.0, shoulderY = 88.0, scale = 2.4
    private static let neckHalf = 10.0, handHalf = 9.0, footHalf = 9.0, armpitHalf = 11.0, legStance = 24.0
    private static let armAngle = 44.0 * Double.pi / 180, armLength = 150.0

    /// Right-half boundary points (offset from centerline), identical order to `bodyPoints`.
    static func bodyPoints(_ values: BodyShapeValues) -> [(Double, Double)] {
        let w = computeBodyShapeWidths(values)
        func px(_ x: Double) -> Double { x * scale }
        let originDx = px(w.shoulder)
        let dirx = cos(armAngle), diry = sin(armAngle)
        let outerDx = diry, outerDy = -dirx, innerDx = -diry, innerDy = dirx
        func armOuter(_ t: Double, _ half: Double) -> (Double, Double) {
            (originDx + dirx * t + outerDx * half, shoulderY + diry * t + outerDy * half)
        }
        func armInner(_ t: Double, _ half: Double) -> (Double, Double) {
            (originDx + dirx * t + innerDx * half, shoulderY + diry * t + innerDy * half)
        }
        let capHalf = max(9, px(w.arm) * 1.3), bicepHalf = px(w.arm), elbowHalf = px(w.elbow), wristHalf = px(w.wrist)
        let thighHalf = px(w.thigh), kneeHalf = px(w.knee), calfHalf = px(w.calf), ankleHalf = px(w.ankle)
        return [
            (neckHalf, 66),
            armOuter(0, capHalf),
            armOuter(armLength * 0.3, bicepHalf),
            armOuter(armLength * 0.6, elbowHalf),
            armOuter(armLength * 0.85, wristHalf),
            armOuter(armLength, handHalf),
            armInner(armLength, handHalf),
            armInner(armLength * 0.85, wristHalf),
            armInner(armLength * 0.6, elbowHalf),
            armInner(armLength * 0.3, bicepHalf),
            armInner(0, armpitHalf),
            (px(w.chest), 124),
            (px(w.upperAbdomen), 158),
            (px(w.waist), 188),
            (px(w.hip), 218),
            (legStance + thighHalf, 280),
            (legStance + kneeHalf, 330),
            (legStance + calfHalf, 372),
            (legStance + ankleHalf, 432),
            (legStance + footHalf, 452),
            (max(4, legStance - footHalf), 452),
            (max(4, legStance - ankleHalf), 432),
            (max(4, legStance - calfHalf), 372),
            (max(4, legStance - kneeHalf), 330),
            (max(4, legStance - thighHalf), 248),
        ]
    }

    /// The closed outline's cubic segments: start point + [(cp1, cp2, end)] in viewBox space.
    /// Coordinates are rounded to 1 decimal like the web's `toFixed(1)` path string.
    public static func outline(_ values: BodyShapeValues) -> (start: (Double, Double), curves: [((Double, Double), (Double, Double), (Double, Double))]) {
        let right = bodyPoints(values)
        let left = right.reversed().map { (-$0.0, $0.1) }
        let pts = (right + left).map { (cx + $0.0, $0.1) }
        let n = pts.count
        func at(_ i: Int) -> (Double, Double) { pts[((i % n) + n) % n] }
        func r1(_ v: Double) -> Double { (v * 10).rounded() / 10 }
        func r(_ p: (Double, Double)) -> (Double, Double) { (r1(p.0), r1(p.1)) }
        var curves: [((Double, Double), (Double, Double), (Double, Double))] = []
        for i in 0..<n {
            let p0 = at(i - 1), p1 = at(i), p2 = at(i + 1), p3 = at(i + 2)
            let c1 = (p1.0 + (p2.0 - p0.0) / 6, p1.1 + (p2.1 - p0.1) / 6)
            let c2 = (p2.0 - (p3.0 - p1.0) / 6, p2.1 - (p3.1 - p1.1) / 6)
            curves.append((r(c1), r(c2), r(p2)))
        }
        return (r(pts[0]), curves)
    }
}
