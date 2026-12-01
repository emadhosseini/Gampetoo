import Charts
import SwiftUI
import GampetooCore

/// Native Swift Charts dashboard replacing Chart.js & Recharts on iOS.
public struct ProgressTabView: View {
    @Environment(GampetooStore.self) private var store

    private var username: String { store.currentUsername ?? "" }

    private var calorieSeries: [DailyMetricEntry] {
        _ = store.revision
        return readMetricLog(SyncKeys.dailyLogHistory).suffix(7)
    }

    private var waterSeries: [DailyMetricEntry] {
        _ = store.revision
        return readMetricLog(SyncKeys.waterLog).suffix(7)
    }

    private var completedWorkoutsCount: Int {
        _ = store.revision
        return store.workoutEngine.getCompletionEntries(username: username).count
    }

    public var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                HStack {
                    Text("پیشرفت")
                        .font(GampetooFont.font(size: 28, weight: .bold))
                        .foregroundStyle(.white)
                    Spacer()
                }
                .padding(.top, 16)

                HStack(spacing: 14) {
                    GampetooInfoCard(
                        systemImage: "checkmark.seal.fill",
                        title: "جلسات تکمیل‌شده",
                        value: DateUtility.toPersianDigits("\(completedWorkoutsCount)"),
                        accentColor: GampetooColors.avocadoLime
                    )
                    GampetooInfoCard(
                        systemImage: "drop.fill",
                        title: "آب امروز",
                        value: "\(DateUtility.toPersianDigits("\(store.todaysWaterGlasses)")) / \(DateUtility.toPersianDigits("\(store.waterGoal)"))",
                        accentColor: .cyan
                    )
                }

                chartCard(
                    title: "روند کالری ۷ روز اخیر",
                    icon: "flame.fill",
                    accent: GampetooColors.avocadoYellow,
                    entries: calorieSeries,
                    unit: "kcal"
                )

                chartCard(
                    title: "روند آب مصرفی ۷ روز اخیر",
                    icon: "drop.fill",
                    accent: .cyan,
                    entries: waterSeries,
                    unit: "لیوان"
                )
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 132)
        }
        .refreshable {
            await store.syncNow()
        }
    }

    private func chartCard(
        title: String,
        icon: String,
        accent: Color,
        entries: [DailyMetricEntry],
        unit: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: icon)
                    .foregroundStyle(accent)
                Text(title)
                    .font(GampetooFont.font(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                Spacer()
                if let latest = entries.last {
                    Text("\(DateUtility.toPersianDigits("\(Int(latest.value.rounded()))")) \(unit)")
                        .font(GampetooFont.font(size: 13, weight: .semibold))
                        .foregroundStyle(accent)
                }
            }

            if entries.isEmpty {
                Text("هنوز داده‌ای ثبت نشده است.")
                    .font(GampetooFont.font(size: 13, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.65))
                    .frame(maxWidth: .infinity, minHeight: 110)
            } else {
                Chart(entries, id: \.date) { item in
                    AreaMark(
                        x: .value("روز", DateUtility.formatShortDate(item.date)),
                        y: .value(unit, item.value)
                    )
                    .foregroundStyle(
                        LinearGradient(
                            colors: [accent.opacity(0.40), accent.opacity(0.02)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .interpolationMethod(.catmullRom)

                    LineMark(
                        x: .value("روز", DateUtility.formatShortDate(item.date)),
                        y: .value(unit, item.value)
                    )
                    .foregroundStyle(accent)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .interpolationMethod(.catmullRom)

                    PointMark(
                        x: .value("روز", DateUtility.formatShortDate(item.date)),
                        y: .value(unit, item.value)
                    )
                    .foregroundStyle(accent)
                }
                .chartXAxis {
                    AxisMarks { _ in
                        AxisValueLabel()
                            .foregroundStyle(Color.white.opacity(0.70))
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading) { _ in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                            .foregroundStyle(Color.white.opacity(0.12))
                        AxisValueLabel()
                            .foregroundStyle(Color.white.opacity(0.60))
                    }
                }
                .frame(height: 150)
            }
        }
        .padding(18)
        .gampetooGlassPanel(cornerRadius: 24)
    }

    private func readMetricLog(_ baseKey: String) -> [DailyMetricEntry] {
        guard let raw = store.kvStore.get(SyncKeys.scoped(baseKey, username: username)),
              let data = raw.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([DailyMetricEntry].self, from: data) else {
            return []
        }
        return decoded.sorted { $0.date < $1.date }
    }
}
