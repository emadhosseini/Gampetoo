import SwiftUI
import GampetooCore

/// Port of `ActivityDetailPage.tsx` (bleed-top route `/progress/activity`; present full-screen).
/// Workout-derived and manually logged calories are merged per day for the chart; "+" opens `ActivityLogSheet`.
public struct ActivityDetailView: View {
    @Environment(GampetooStore.self) private var store
    private let onBack: () -> Void

    @State private var logOpen = false

    private static let workoutColor = Color(statHex: 0xF97316)
    private static let manualColor = Color(statHex: 0x38BDF8)

    public init(onBack: @escaping () -> Void) {
        self.onBack = onBack
    }

    public var body: some View {
        let _ = store.revision
        let username = store.currentUsername ?? ""
        let activity = ActivityLogEngine(store: store.kvStore)
        let workout = WorkoutCalorieEngine(store: store.kvStore)
        let workoutCalories = workout.getWorkoutCalories(username: username)
        let manualCalories = activity.getActivityCalories(username: username)

        GampetooStatChartPage(
            title: "فعالیت روزانه",
            unitLabel: "کالری",
            color: Self.workoutColor,
            history: StatBuckets.mergeHistories(
                activity.getActivityHistory(username: username),
                workout.getWorkoutCalorieHistory(username: username)),
            minYStep: 50,
            valuePrecision: 0,
            onBack: onBack,
            onAdd: { logOpen = true },
            addLabel: "ثبت فعالیت",
            missingDays: .zero,
            chartType: .bar,
            defaultRange: .week,
            availableRanges: [.week, .month, .sixMonth, .year],
            showSummary: false,
            summaryLabels: StatSummaryLabels(
                day: "فعالیت امروز", daily: "فعالیت روزانه", monthly: "میانگین فعالیت ماهیانه")
        ) {
            todayCard(workout: workoutCalories, manual: manualCalories)
        }
        .overlay { ActivityLogSheet(isPresented: $logOpen, onLogged: {}) }
        .gampetooModalHost()
    }

    private func todayCard(workout: Double, manual: Double) -> some View {
        VStack(spacing: 0) {
            Text("جزئیات امروز")
                .font(GampetooFont.font(size: 14))
                .foregroundStyle(.white.opacity(0.6))

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(StatFormat.number(workout + manual))
                    .font(GampetooFont.font(size: 24, weight: .bold))
                    .foregroundStyle(.white)
                Text("کالری")
                    .font(GampetooFont.font(size: 14))
                    .foregroundStyle(.white.opacity(0.6))
            }
            .padding(.top, 4)

            Rectangle().fill(Color.white.opacity(0.1)).frame(height: 1).padding(.top, 16)

            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        dot(Self.workoutColor)
                        caption("برنامه تمرینی")
                    }
                    figure(workout)
                }
                Spacer(minLength: 0)
                // `text-left` in an RTL page: aligned to the physical left (trailing).
                VStack(alignment: .trailing, spacing: 4) {
                    HStack(spacing: 8) {
                        caption("سایر فعالیت‌ها")
                        dot(Self.manualColor)
                    }
                    figure(manual)
                }
            }
            .padding(.top, 16)

            splitBar(workout: workout, manual: manual)
                .frame(height: 8)
                .padding(.top, 16)
        }
        .padding(20)
        .gampetooGlassPanel(cornerRadius: 24)
    }

    private func dot(_ color: Color) -> some View {
        Circle().fill(color).frame(width: 10, height: 10)
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(GampetooFont.font(size: 14))
            .foregroundStyle(.white.opacity(0.6))
    }

    private func figure(_ value: Double) -> some View {
        Text(StatFormat.number(value))
            .font(GampetooFont.font(size: 20, weight: .bold))
            .foregroundStyle(.white)
    }

    private func splitBar(workout: Double, manual: Double) -> some View {
        GeometryReader { geo in
            let total = workout + manual
            if total > 0 {
                // Only non-zero sources get a segment (and the 4pt gap between them).
                let gap: CGFloat = workout > 0 && manual > 0 ? 4 : 0
                let available = geo.size.width - gap
                HStack(spacing: gap) {
                    if workout > 0 {
                        Capsule().fill(Self.workoutColor).frame(width: available * CGFloat(workout / total))
                    }
                    if manual > 0 {
                        Capsule().fill(Self.manualColor).frame(width: available * CGFloat(manual / total))
                    }
                }
                .animation(.easeInOut(duration: 0.3), value: [workout, manual])
            } else {
                Capsule().fill(Color.white.opacity(0.1))
            }
        }
    }
}
