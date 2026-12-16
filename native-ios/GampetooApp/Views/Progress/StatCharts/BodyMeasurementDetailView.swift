import SwiftUI
import GampetooCore

/// Port of `BodyMeasurementDetailPage.tsx` (route `/progress/body-measurements/:type`, not bleed-top).
/// "+" opens `BodyMeasurementSheet` for the same metric. The web's invalid-`:type` redirect has no
/// counterpart: `MeasurementType` is already an enum.
public struct BodyMeasurementDetailView: View {
    @Environment(GampetooStore.self) private var store
    private let type: MeasurementType
    private let onBack: () -> Void

    @State private var sheetOpen = false

    public init(type: MeasurementType, onBack: @escaping () -> Void) {
        self.type = type
        self.onBack = onBack
    }

    public var body: some View {
        let _ = store.revision
        let history = BodyMeasurementsEngine(store: store.kvStore)
            .getHistory(type, username: store.currentUsername ?? "")
            .map { DailyMetricEntry(date: $0.date, value: $0.value) }

        GampetooStatChartPage(
            title: type.labelFa,
            unitLabel: "سانتی‌متر",
            color: Color(statHex: UInt32(type.colorHex, radix: 16) ?? 0xFFFFFF),
            history: history,
            minYStep: 1,
            valuePrecision: 1,
            onBack: onBack,
            onAdd: { sheetOpen = true },
            addLabel: "افزودن \(type.labelFa)",
            defaultRange: .month,
            availableRanges: [.month, .sixMonth, .year],
            summaryLabels: StatSummaryLabels(day: "مقدار فعلی", daily: "میانگین روزانه", monthly: "میانگین ماهیانه"),
            bleedTop: false
        )
        .overlay {
            if sheetOpen {
                BodyMeasurementSheet(type: type, isPresented: $sheetOpen, onSaved: {})
            }
        }
        .gampetooModalHost()
    }
}
