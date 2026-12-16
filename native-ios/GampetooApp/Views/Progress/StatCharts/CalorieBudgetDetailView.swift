import SwiftUI
import GampetooCore

/// Port of `CalorieBudgetDetailPage.tsx` (route `/progress/calorie-budget`, not bleed-top, no "+").
public struct CalorieBudgetDetailView: View {
    @Environment(GampetooStore.self) private var store
    private let onBack: () -> Void

    @State private var range: StatRangeKey = .week

    public init(onBack: @escaping () -> Void) {
        self.onBack = onBack
    }

    public var body: some View {
        let _ = store.revision
        let username = store.currentUsername ?? ""
        let history = CalorieBudget.history(
            target: store.nutritionEngine.getCalorieTarget(username: username),
            consumed: StatHistory.calorieHistory(store: store.kvStore, username: username),
            workoutBurned: WorkoutCalorieEngine(store: store.kvStore).getWorkoutCalorieHistory(username: username),
            activityBurned: ActivityLogEngine(store: store.kvStore).getActivityHistory(username: username))
        let summaryRange: StatRangeKey = range == .month ? .month : .week
        let weekStartDay = StatWindow.weekStartDayNumber(store.nutritionEngine.getAppSettings(username: username).weekStart)
        let summary = CalorieBudget.summary(range: summaryRange, history: history, weekStartDay: weekStartDay)

        GampetooStatChartPage(
            title: "روند کالری مجاز",
            unitLabel: "کالری",
            color: Color(statHex: 0x4ADE80),
            history: history,
            minYStep: 100,
            valuePrecision: 0,
            onBack: onBack,
            missingDays: .gap,
            chartType: .bar,
            signedBars: true,
            negativeColor: Color(statHex: 0xF87171),
            defaultRange: .week,
            availableRanges: [.week, .month],
            onRangeChange: { range = $0 },
            bleedTop: false
        ) {
            VStack(spacing: 12) {
                Text(CalorieBudget.explanation)
                    .font(GampetooFont.font(size: 12))
                    .lineSpacing(6)
                    .foregroundStyle(.white.opacity(0.5))
                    .frame(maxWidth: .infinity, alignment: .leading)

                Text(CalorieBudget.describe(range: summaryRange, total: summary.total, daysCounted: summary.daysCounted))
                    .font(GampetooFont.font(size: 14))
                    .lineSpacing(7)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.05)))
            }
            .padding(20)
            .gampetooGlassPanel(cornerRadius: 24)
        }
    }
}
