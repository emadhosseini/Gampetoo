import SwiftUI
import GampetooCore

/// Port of `CaloriesDetailPage.tsx` (bleed-top route `/progress/calories`; present full-screen).
/// "+" opens the shared quick-add food flow.
public struct CaloriesDetailView: View {
    @Environment(GampetooStore.self) private var store
    private let onBack: () -> Void

    @State private var foodFlowOpen = false

    public init(onBack: @escaping () -> Void) {
        self.onBack = onBack
    }

    public var body: some View {
        let _ = store.revision
        let username = store.currentUsername ?? ""

        GampetooStatChartPage(
            title: "کالری روزانه",
            unitLabel: "کالری",
            color: Color(statHex: 0x9DC730),
            history: StatHistory.calorieHistory(store: store.kvStore, username: username),
            minYStep: 50,
            valuePrecision: 0,
            onBack: onBack,
            onAdd: { foodFlowOpen = true },
            addLabel: "ثبت غذا",
            targetValue: store.nutritionEngine.getCalorieTarget(username: username),
            targetLabel: "کالری هدف",
            missingDays: .zero,
            chartType: .bar,
            defaultRange: .week,
            availableRanges: [.week, .month, .sixMonth, .year],
            showSummary: false,
            summaryLabels: StatSummaryLabels(
                day: "کالری دریافتی امروز", daily: "کالری روزانه", monthly: "میانگین کالری ماهیانه")
        )
        .quickAddMealFlow(trigger: $foodFlowOpen)
        .gampetooModalHost()
    }
}
