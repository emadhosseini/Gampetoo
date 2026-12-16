import ActivityKit
#if canImport(AppIntents)
import AppIntents
#endif
import SwiftUI
import WidgetKit

private let gampetooAppGroupId = "group.com.gampetoo.app.native"
private let gampetooWidgetSnapshotKey = "gampetoo_widget_snapshot_v1"

struct GampetooSnapshot: Codable {
    var date: String
    var workoutTitle: String
    var workoutActivity: String
    var workoutCompleted: Bool
    var completedExercises: Int?
    var totalExercises: Int?
    var caloriesConsumed: Int
    var caloriesTarget: Int
    var proteinGrams: Int
    var proteinTarget: Int?
    var waterGlasses: Int
    var waterGoal: Int

    var effectiveProteinTarget: Int {
        let pt = proteinTarget ?? 0
        return pt > 0 ? pt : 150
    }

    static let placeholder = GampetooSnapshot(
        date: "",
        workoutTitle: "تمرین بالاتنه",
        workoutActivity: "workout",
        workoutCompleted: false,
        completedExercises: 2,
        totalExercises: 6,
        caloriesConsumed: 1420,
        caloriesTarget: 2100,
        proteinGrams: 112,
        proteinTarget: 150,
        waterGlasses: 5,
        waterGoal: 8
    )

    static func load() -> GampetooSnapshot {
        let store = UserDefaults(suiteName: gampetooAppGroupId) ?? UserDefaults.standard
        guard let data = store.data(forKey: gampetooWidgetSnapshotKey),
              let decoded = try? JSONDecoder().decode(GampetooSnapshot.self, from: data) else {
            return .placeholder
        }
        return decoded
    }
}

struct GampetooWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: GampetooSnapshot
}

struct GampetooTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> GampetooWidgetEntry {
        GampetooWidgetEntry(date: Date(), snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (GampetooWidgetEntry) -> Void) {
        completion(GampetooWidgetEntry(date: Date(), snapshot: .load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<GampetooWidgetEntry>) -> Void) {
        let entry = GampetooWidgetEntry(date: Date(), snapshot: .load())
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 30, to: Date()) ?? Date()
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }
}

private struct ForestWidgetBackground: View {
    private let bgTop = Color(red: 28 / 255, green: 68 / 255, blue: 35 / 255)
    private let bgBottom = Color(red: 14 / 255, green: 36 / 255, blue: 19 / 255)

    var body: some View {
        ZStack {
            LinearGradient(colors: [bgTop, bgBottom], startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(
                colors: [Color(red: 157 / 255, green: 199 / 255, blue: 48 / 255).opacity(0.14), .clear],
                center: .topTrailing,
                startRadius: 8,
                endRadius: 170
            )
        }
    }
}

private extension View {
    @ViewBuilder
    func gampetooWidgetBackground() -> some View {
        if #available(iOSApplicationExtension 17.0, *) {
            self.containerBackground(for: .widget) {
                ForestWidgetBackground()
            }
        } else {
            self.background(ForestWidgetBackground())
        }
    }

    @ViewBuilder
    func gampetooLegacyWidgetPadding(horizontal: CGFloat, vertical: CGFloat) -> some View {
        if #available(iOSApplicationExtension 17.0, *) {
            // iOS 17+ containerBackground already provides native widget margins.
            self
        } else {
            self.padding(.horizontal, horizontal).padding(.vertical, vertical)
        }
    }
}

private struct WidgetMetricRing: View {
    let valueText: String
    let label: String
    let progress: Double
    let ringColor: Color
    let size: CGFloat
    let lineWidth: CGFloat
    let valueFontSize: CGFloat
    var iconName: String? = nil

    private var clampedProgress: Double {
        min(1.0, max(0.0, progress))
    }

    var body: some View {
        VStack(spacing: 5) {
            ZStack {
                Circle()
                    .stroke(.white.opacity(0.12), lineWidth: lineWidth)

                if clampedProgress > 0 {
                    Circle()
                        .trim(from: 0, to: clampedProgress)
                        .stroke(
                            ringColor,
                            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                }

                VStack(spacing: 1) {
                    if let iconName {
                        Image(systemName: iconName)
                            .font(.system(size: size * 0.16, weight: .semibold))
                            .foregroundStyle(ringColor)
                    }
                    Text(verbatim: valueText)
                        .font(.system(size: valueFontSize, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(.horizontal, lineWidth + 3)
                }
            }
            .frame(width: size, height: size)

            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.75))
                .lineLimit(1)
        }
    }
}

struct GampetooDailyWidgetView: View {
    let entry: GampetooWidgetEntry
    @Environment(\.widgetFamily) private var family

    private let accentYellow = Color(red: 250 / 255, green: 234 / 255, blue: 92 / 255)
    private let accentLime = Color(red: 157 / 255, green: 199 / 255, blue: 48 / 255)
    private let calorieEmerald = Color(red: 74 / 255, green: 222 / 255, blue: 128 / 255)
    private let waterSky = Color(red: 56 / 255, green: 189 / 255, blue: 248 / 255)

    private var snapshot: GampetooSnapshot { entry.snapshot }

    private var calorieProgress: Double {
        guard snapshot.caloriesTarget > 0 else { return 0 }
        return Double(snapshot.caloriesConsumed) / Double(snapshot.caloriesTarget)
    }

    private var proteinProgress: Double {
        let target = snapshot.effectiveProteinTarget
        guard target > 0 else { return 0 }
        return Double(snapshot.proteinGrams) / Double(target)
    }

    private var waterProgress: Double {
        guard snapshot.waterGoal > 0 else { return 0 }
        return Double(snapshot.waterGlasses) / Double(snapshot.waterGoal)
    }

    private var statusIconName: String {
        if snapshot.workoutCompleted {
            return "checkmark.circle.fill"
        }
        return snapshot.workoutActivity == "workout"
            ? "figure.strengthtraining.traditional"
            : "figure.walk"
    }

    private var workoutTitleText: String {
        snapshot.workoutTitle.isEmpty ? "برنامه امروز" : snapshot.workoutTitle
    }

    var body: some View {
        Group {
            if family == .systemSmall {
                smallLayout
            } else {
                mediumLayout
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .gampetooWidgetBackground()
    }

    private var smallLayout: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Text(workoutTitleText)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                Spacer(minLength: 4)

                ZStack {
                    Circle()
                        .fill(.white.opacity(0.10))
                    Image(systemName: statusIconName)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(snapshot.workoutCompleted ? accentLime : accentYellow)
                }
                .frame(width: 22, height: 22)
            }

            Rectangle()
                .fill(.white.opacity(0.10))
                .frame(height: 0.75)

            Spacer(minLength: 0)

            HStack(spacing: 8) {
                WidgetMetricRing(
                    valueText: "\(snapshot.caloriesConsumed)",
                    label: "کالری",
                    progress: calorieProgress,
                    ringColor: calorieEmerald,
                    size: 52,
                    lineWidth: 5,
                    valueFontSize: 12.5
                )
                .frame(maxWidth: .infinity)

                WidgetMetricRing(
                    valueText: "\(snapshot.proteinGrams)g",
                    label: "پروتئین",
                    progress: proteinProgress,
                    ringColor: accentYellow,
                    size: 52,
                    lineWidth: 5,
                    valueFontSize: 12.5
                )
                .frame(maxWidth: .infinity)
            }

            Spacer(minLength: 0)
        }
        .gampetooLegacyWidgetPadding(horizontal: 12, vertical: 12)
    }

    private var mediumLayout: some View {
        VStack(spacing: 7) {
            HStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(.white.opacity(0.10))
                    Image(systemName: statusIconName)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(snapshot.workoutCompleted ? accentLime : accentYellow)
                }
                .frame(width: 24, height: 24)

                Text(workoutTitleText)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                if snapshot.workoutActivity == "workout",
                   let total = snapshot.totalExercises, total > 0 {
                    let done = snapshot.completedExercises ?? 0
                    Text(verbatim: "\(done)/\(total)")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(done >= total ? accentLime : .white.opacity(0.85))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(.white.opacity(0.10), in: Capsule())
                }

                Spacer(minLength: 8)

                Text("Gampetoo")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(accentYellow.opacity(0.92))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.white.opacity(0.08), in: Capsule())
            }

            Rectangle()
                .fill(.white.opacity(0.10))
                .frame(height: 0.75)

            Spacer(minLength: 0)

            HStack(spacing: 0) {
                WidgetMetricRing(
                    valueText: "\(snapshot.caloriesConsumed)",
                    label: "کالری",
                    progress: calorieProgress,
                    ringColor: calorieEmerald,
                    size: 58,
                    lineWidth: 5.5,
                    valueFontSize: 13.5
                )
                .frame(maxWidth: .infinity)

                WidgetMetricRing(
                    valueText: "\(snapshot.proteinGrams)g",
                    label: "پروتئین",
                    progress: proteinProgress,
                    ringColor: accentYellow,
                    size: 58,
                    lineWidth: 5.5,
                    valueFontSize: 13.5
                )
                .frame(maxWidth: .infinity)

                WidgetMetricRing(
                    valueText: "\(snapshot.waterGlasses)",
                    label: "آب",
                    progress: waterProgress,
                    ringColor: waterSky,
                    size: 58,
                    lineWidth: 5.5,
                    valueFontSize: 13.5,
                    iconName: "drop.fill"
                )
                .frame(maxWidth: .infinity)
            }

            Spacer(minLength: 0)
        }
        .gampetooLegacyWidgetPadding(horizontal: 14, vertical: 12)
    }
}

struct GampetooDailyWidget: Widget {
    let kind: String = "GampetooDailyWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: GampetooTimelineProvider()) { entry in
            GampetooDailyWidgetView(entry: entry)
        }
        .configurationDisplayName("برنامه امروز گامپتو")
        .description("خلاصه تمرین امروز، کالری، پروتئین و آب")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

/// Bounded, non-greedy live countdown text for Dynamic Island & Lock Screen.
///
/// Forces `en_US_POSIX` tabular numerals and an explicit finite width frame so
/// ActivityKit never proposes infinite horizontal width and never overflows or
/// fades on either side (even under Persian locale or larger Dynamic Type).
@available(iOS 16.2, *)
private struct FixedCountdownText: View {
    let range: ClosedRange<Date>
    let font: Font
    let color: Color
    let width: CGFloat
    var alignment: Alignment = .trailing
    var textAlignment: TextAlignment = .trailing
    var minScale: CGFloat = 0.65

    var body: some View {
        countdownLabel
            .frame(width: width, alignment: alignment)
            .dynamicTypeSize(.medium)
            .environment(\.locale, Locale(identifier: "en_US_POSIX"))
            .environment(\.layoutDirection, .leftToRight)
    }

    @ViewBuilder
    private var countdownLabel: some View {
        let base = Text(timerInterval: range, pauseTime: nil, countsDown: true, showsHours: false)
            .font(font)
            .monospacedDigit()
            .foregroundStyle(color)
            .multilineTextAlignment(textAlignment)
            .lineLimit(1)
            .minimumScaleFactor(minScale)

        if #available(iOSApplicationExtension 17.0, *) {
            base.contentTransition(.numericText(countsDown: true))
        } else {
            base
        }
    }
}

@available(iOS 17.0, *)
private struct IslandCircleActionButton<Intent: AppIntent>: View {
    let intent: Intent
    let icon: String
    let label: String
    let circleFill: Color
    let iconColor: Color

    var body: some View {
        Button(intent: intent) {
            VStack(spacing: 3) {
                ZStack {
                    Circle()
                        .fill(circleFill)
                    Image(systemName: icon)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(iconColor)
                }
                .frame(width: 34, height: 34)

                Text(label)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.8))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }
}

@available(iOS 17.0, *)
private struct LockScreenPillActionButton<Intent: AppIntent>: View {
    let intent: Intent
    let icon: String
    let label: String
    let fill: Color
    let foreground: Color

    var body: some View {
        Button(intent: intent) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .bold))
                Text(label)
                    .font(.system(size: 11, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .padding(.horizontal, 6)
            .background(fill, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

@available(iOS 17.0, *)
private struct WatchSmartStackActionButton<Intent: AppIntent>: View {
    let intent: Intent
    let icon: String?
    let label: String?
    let fill: Color
    let foreground: Color

    var body: some View {
        Button(intent: intent) {
            HStack(spacing: 3) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 10.5, weight: .bold))
                }
                if let label {
                    Text(verbatim: label)
                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity)
            .frame(height: 24)
            .background(fill, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

@available(iOS 16.2, *)
private struct GampetooLockScreenLiveActivityContent: View {
    let state: GampetooRestTimerAttributes.ContentState
    let restRange: ClosedRange<Date>?
    let subtitle: String
    let isCompactWatch: Bool

    private let accentYellow = Color(red: 250 / 255, green: 234 / 255, blue: 92 / 255)
    private let accentLime = Color(red: 157 / 255, green: 199 / 255, blue: 48 / 255)
    private let waterSky = Color(red: 56 / 255, green: 189 / 255, blue: 248 / 255)

    var body: some View {
        if isCompactWatch {
            watchSmartStackBody
        } else {
            iphoneLockScreenBody
        }
    }

    private var watchSmartStackBody: some View {
        VStack(spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: restRange != nil ? "timer" : "figure.strengthtraining.traditional")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(restRange != nil ? accentYellow : accentLime)

                Text(state.exerciseName.isEmpty ? state.workoutTitle : state.exerciseName)
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)

                Spacer(minLength: 3)

                if let restRange {
                    FixedCountdownText(
                        range: restRange,
                        font: .system(size: 15, weight: .bold, design: .rounded),
                        color: accentYellow,
                        width: 46,
                        alignment: .leading,
                        textAlignment: .leading,
                        minScale: 0.72
                    )
                } else if state.totalSets > 0 {
                    Text(verbatim: "\(state.completedSets)/\(state.totalSets)")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(accentLime)
                        .fixedSize()
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.white.opacity(0.12), in: Capsule())
                } else if state.totalExercises > 0 {
                    Text(verbatim: "\(state.completedExercises)/\(state.totalExercises)")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(accentLime)
                        .fixedSize()
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.white.opacity(0.12), in: Capsule())
                }
            }

            if let restRange {
                ProgressView(timerInterval: restRange, countsDown: true) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .tint(accentYellow)
            } else if state.totalExercises > 0 {
                ProgressView(
                    value: Double(min(state.completedExercises, state.totalExercises)),
                    total: Double(max(1, state.totalExercises))
                )
                .tint(accentLime)
            }

            if #available(iOSApplicationExtension 17.0, *) {
                HStack(spacing: 5) {
                    if restRange != nil {
                        WatchSmartStackActionButton(
                            intent: GampetooSkipRestIntent(),
                            icon: "forward.end.fill",
                            label: nil,
                            fill: accentYellow,
                            foreground: .black
                        )
                        WatchSmartStackActionButton(
                            intent: GampetooAdjustRestIntent(deltaSeconds: 30),
                            icon: nil,
                            label: "+30",
                            fill: .white.opacity(0.15),
                            foreground: .white
                        )
                        WatchSmartStackActionButton(
                            intent: GampetooAdjustRestIntent(deltaSeconds: -15),
                            icon: nil,
                            label: "-15",
                            fill: .white.opacity(0.15),
                            foreground: .white
                        )
                    } else {
                        WatchSmartStackActionButton(
                            intent: GampetooCompleteNextSetIntent(),
                            icon: "checkmark",
                            label: "ست",
                            fill: accentLime,
                            foreground: .black
                        )
                        WatchSmartStackActionButton(
                            intent: GampetooStartRestIntent(),
                            icon: "timer",
                            label: nil,
                            fill: .white.opacity(0.15),
                            foreground: accentYellow
                        )
                        WatchSmartStackActionButton(
                            intent: GampetooLogWaterIntent(),
                            icon: "drop.fill",
                            label: nil,
                            fill: waterSky.opacity(0.22),
                            foreground: waterSky
                        )
                    }
                }
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    private var iphoneLockScreenBody: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill((restRange != nil ? accentYellow : accentLime).opacity(0.18))
                    Image(systemName: restRange != nil ? "timer" : "figure.strengthtraining.traditional")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(restRange != nil ? accentYellow : accentLime)
                }
                .frame(width: 38, height: 38)

                VStack(alignment: .leading, spacing: 3) {
                    Text(state.exerciseName)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    Text(subtitle)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                if let restRange {
                    FixedCountdownText(
                        range: restRange,
                        font: .system(size: 22, weight: .bold, design: .rounded),
                        color: accentYellow,
                        width: 72,
                        alignment: .leading,
                        textAlignment: .leading,
                        minScale: 0.72
                    )
                } else if state.totalExercises > 0 {
                    Text(verbatim: "\(state.completedExercises)/\(state.totalExercises)")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(accentLime)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.white.opacity(0.10), in: Capsule())
                }
            }

            if let restRange {
                ProgressView(timerInterval: restRange, countsDown: true) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .tint(accentYellow)
            } else if state.totalExercises > 0 {
                ProgressView(
                    value: Double(min(state.completedExercises, state.totalExercises)),
                    total: Double(max(1, state.totalExercises))
                )
                .tint(accentLime)
            }

            if #available(iOSApplicationExtension 17.0, *) {
                HStack(spacing: 8) {
                    if restRange != nil {
                        LockScreenPillActionButton(
                            intent: GampetooSkipRestIntent(),
                            icon: "forward.end.fill",
                            label: "رد کردن",
                            fill: accentYellow,
                            foreground: .black
                        )
                        LockScreenPillActionButton(
                            intent: GampetooAdjustRestIntent(deltaSeconds: 30),
                            icon: "plus",
                            label: "۳۰ ثانیه",
                            fill: .white.opacity(0.14),
                            foreground: .white
                        )
                        LockScreenPillActionButton(
                            intent: GampetooAdjustRestIntent(deltaSeconds: -15),
                            icon: "minus",
                            label: "۱۵ ثانیه",
                            fill: .white.opacity(0.14),
                            foreground: .white
                        )
                    } else {
                        LockScreenPillActionButton(
                            intent: GampetooCompleteNextSetIntent(),
                            icon: "checkmark",
                            label: "ثبت ست",
                            fill: accentLime,
                            foreground: .black
                        )
                        LockScreenPillActionButton(
                            intent: GampetooStartRestIntent(),
                            icon: "timer",
                            label: "استراحت",
                            fill: .white.opacity(0.14),
                            foreground: accentYellow
                        )
                        LockScreenPillActionButton(
                            intent: GampetooLogWaterIntent(),
                            icon: "drop.fill",
                            label: "+۱ آب",
                            fill: waterSky.opacity(0.20),
                            foreground: waterSky
                        )
                    }
                }
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }
}

@available(iOSApplicationExtension 18.0, *)
private struct GampetooAdaptiveActivityFamilyView: View {
    @Environment(\.activityFamily) private var activityFamily
    let state: GampetooRestTimerAttributes.ContentState
    let restRange: ClosedRange<Date>?
    let subtitle: String

    var body: some View {
        GampetooLockScreenLiveActivityContent(
            state: state,
            restRange: restRange,
            subtitle: subtitle,
            isCompactWatch: activityFamily == .small
        )
    }
}

@available(iOS 16.2, *)
struct GampetooRestLiveActivity: Widget {
    private let accentYellow = Color(red: 250 / 255, green: 234 / 255, blue: 92 / 255)
    private let accentLime = Color(red: 157 / 255, green: 199 / 255, blue: 48 / 255)
    private let waterSky = Color(red: 56 / 255, green: 189 / 255, blue: 248 / 255)
    private let actionRed = Color(red: 255 / 255, green: 69 / 255, blue: 58 / 255)
    private let bgForest = Color(red: 19 / 255, green: 47 / 255, blue: 24 / 255)

    private func activeRestRange(for state: GampetooRestTimerAttributes.ContentState) -> ClosedRange<Date>? {
        guard state.isResting else { return nil }
        let now = Date()
        guard state.endAt > now else { return nil }
        let start = state.endAt.addingTimeInterval(-TimeInterval(max(1, state.totalSeconds)))
        return min(start, now)...state.endAt
    }

    private func subtitleText(for state: GampetooRestTimerAttributes.ContentState, isResting: Bool) -> String {
        var parts: [String] = []
        if state.totalSets > 0 {
            parts.append("ست \(state.completedSets) از \(state.totalSets)")
        }
        if isResting {
            parts.append("استراحت")
        } else if !state.workoutTitle.isEmpty {
            parts.append(state.workoutTitle)
        } else {
            parts.append("آماده ست بعدی")
        }
        return parts.joined(separator: " · ")
    }

    var body: some WidgetConfiguration {
        let config = ActivityConfiguration(for: GampetooRestTimerAttributes.self) { context in
            let state = context.state
            let restRange = activeRestRange(for: state)
            let subtitle = subtitleText(for: state, isResting: restRange != nil)

            Group {
                if #available(iOSApplicationExtension 18.0, *) {
                    GampetooAdaptiveActivityFamilyView(
                        state: state,
                        restRange: restRange,
                        subtitle: subtitle
                    )
                } else {
                    GampetooLockScreenLiveActivityContent(
                        state: state,
                        restRange: restRange,
                        subtitle: subtitle,
                        isCompactWatch: false
                    )
                }
            }
            .activityBackgroundTint(bgForest)
        } dynamicIsland: { context in
            let state = context.state
            let restRange = activeRestRange(for: state)

            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Group {
                        if let restRange {
                            FixedCountdownText(
                                range: restRange,
                                font: .system(size: 20, weight: .bold, design: .rounded),
                                color: accentYellow,
                                width: 64,
                                alignment: .leading,
                                textAlignment: .leading,
                                minScale: 0.72
                            )
                        } else if state.totalExercises > 0 {
                            Text(verbatim: "\(state.completedExercises)/\(state.totalExercises)")
                                .font(.system(size: 13.5, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(accentLime)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(.white.opacity(0.12), in: Capsule())
                        }
                    }
                    .padding(.leading, 6)
                    .padding(.top, 2)
                }

                DynamicIslandExpandedRegion(.trailing) {
                    ZStack {
                        Circle()
                            .fill((restRange != nil ? accentYellow : accentLime).opacity(0.20))
                        Image(systemName: restRange != nil ? "timer" : "figure.strengthtraining.traditional")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(restRange != nil ? accentYellow : accentLime)
                    }
                    .frame(width: 30, height: 30)
                    .padding(.trailing, 6)
                    .padding(.top, 2)
                }

                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 7) {
                        HStack(spacing: 6) {
                            Text(state.exerciseName)
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)

                            Spacer(minLength: 4)

                            Text(subtitleText(for: state, isResting: restRange != nil))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.white.opacity(0.68))
                                .lineLimit(1)
                        }

                        if let restRange {
                            ProgressView(timerInterval: restRange, countsDown: true) {
                                EmptyView()
                            } currentValueLabel: {
                                EmptyView()
                            }
                            .tint(accentYellow)
                        } else if state.totalExercises > 0 {
                            ProgressView(
                                value: Double(min(state.completedExercises, state.totalExercises)),
                                total: Double(max(1, state.totalExercises))
                            )
                            .tint(accentLime)
                        }

                        if #available(iOSApplicationExtension 17.0, *) {
                            HStack(spacing: 6) {
                                if restRange != nil {
                                    IslandCircleActionButton(
                                        intent: GampetooSkipRestIntent(),
                                        icon: "forward.end.fill",
                                        label: "رد کردن",
                                        circleFill: accentYellow,
                                        iconColor: .black
                                    )
                                    IslandCircleActionButton(
                                        intent: GampetooAdjustRestIntent(deltaSeconds: 30),
                                        icon: "plus",
                                        label: "۳۰+ ث",
                                        circleFill: .white.opacity(0.16),
                                        iconColor: .white
                                    )
                                    IslandCircleActionButton(
                                        intent: GampetooAdjustRestIntent(deltaSeconds: -15),
                                        icon: "minus",
                                        label: "۱۵- ث",
                                        circleFill: .white.opacity(0.16),
                                        iconColor: .white
                                    )
                                    IslandCircleActionButton(
                                        intent: GampetooEndActivityIntent(),
                                        icon: "xmark",
                                        label: "بستن",
                                        circleFill: actionRed,
                                        iconColor: .white
                                    )
                                } else {
                                    IslandCircleActionButton(
                                        intent: GampetooCompleteNextSetIntent(),
                                        icon: "checkmark",
                                        label: "ثبت ست",
                                        circleFill: accentLime,
                                        iconColor: .black
                                    )
                                    IslandCircleActionButton(
                                        intent: GampetooStartRestIntent(),
                                        icon: "timer",
                                        label: "استراحت",
                                        circleFill: accentYellow.opacity(0.22),
                                        iconColor: accentYellow
                                    )
                                    IslandCircleActionButton(
                                        intent: GampetooLogWaterIntent(),
                                        icon: "drop.fill",
                                        label: "+۱ آب",
                                        circleFill: waterSky.opacity(0.22),
                                        iconColor: waterSky
                                    )
                                    IslandCircleActionButton(
                                        intent: GampetooEndActivityIntent(),
                                        icon: "xmark",
                                        label: "بستن",
                                        circleFill: actionRed,
                                        iconColor: .white
                                    )
                                }
                            }
                        }
                    }
                    .environment(\.layoutDirection, .rightToLeft)
                    .padding(.horizontal, 10)
                    .padding(.top, 2)
                    .padding(.bottom, 4)
                }
            } compactLeading: {
                Image(systemName: restRange != nil ? "timer" : "figure.strengthtraining.traditional")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(restRange != nil ? accentYellow : accentLime)
                    .frame(width: 20, height: 20, alignment: .center)
                    .padding(.leading, 4)
            } compactTrailing: {
                if let restRange {
                    FixedCountdownText(
                        range: restRange,
                        font: .system(size: 11.5, weight: .bold, design: .rounded),
                        color: accentYellow,
                        width: 38,
                        alignment: .trailing,
                        textAlignment: .trailing,
                        minScale: 0.6
                    )
                    .padding(.trailing, 4)
                } else if state.totalExercises > 0 {
                    Text(verbatim: "\(state.completedExercises)/\(state.totalExercises)")
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(accentLime)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                        .frame(maxWidth: 36, alignment: .trailing)
                        .dynamicTypeSize(.medium)
                        .environment(\.locale, Locale(identifier: "en_US_POSIX"))
                        .environment(\.layoutDirection, .leftToRight)
                        .padding(.trailing, 4)
                } else {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(accentLime)
                        .frame(width: 20, height: 20, alignment: .center)
                        .padding(.trailing, 4)
                }
            } minimal: {
                Image(systemName: restRange != nil ? "timer" : "figure.strengthtraining.traditional")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(restRange != nil ? accentYellow : accentLime)
            }
        }

        if #available(iOSApplicationExtension 18.0, *) {
            return config.supplementalActivityFamilies([.small])
        } else {
            return config
        }
    }
}

@main
struct GampetooWidgetsBundle: WidgetBundle {
    var body: some Widget {
        GampetooDailyWidget()
        if #available(iOS 16.2, *) {
            GampetooRestLiveActivity()
        }
    }
}
