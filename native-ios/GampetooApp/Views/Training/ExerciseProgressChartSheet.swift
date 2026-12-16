import SwiftUI
import GampetooCore

/// Port of `src/components/progress/ExerciseProgressChartModal.tsx`: heaviest confirmed weight per session as a
/// purple line, 1m / 3m / all range pills, career "بیشترین وزنه" + "مجموع حجم جابه‌جا‌شده" stat chips.
/// Full-size overlay: `.overlay { ExerciseProgressChartSheet(isPresented:, exerciseId:, exerciseName:) }`.
struct ExerciseProgressChartSheet: View {
    @Binding var isPresented: Bool
    let exerciseId: String
    let exerciseName: String

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .gampetooModal(isPresented: $isPresented) {
                ExerciseProgressChartCard(isPresented: $isPresented, exerciseId: exerciseId, exerciseName: exerciseName)
            }
    }
}

private enum ChartRange: CaseIterable {
    case oneMonth, threeMonths, all
    var label: String {
        switch self {
        case .oneMonth: "۱ ماه"
        case .threeMonths: "۳ ماه"
        case .all: "کل"
        }
    }
    var days: Int? {
        switch self {
        case .oneMonth: 30
        case .threeMonths: 90
        case .all: nil
        }
    }
}

/// `computeWeightAxis` (`weightChartAxis.ts`).
private struct WeightAxis {
    var min: Double, max: Double, step: Double

    static func compute(_ values: [Double]) -> WeightAxis {
        let dataMin = values.min() ?? 0, dataMax = values.max() ?? 0
        let tiers: [Double] = [0.5, 1, 2, 5, 10, 20, 50]
        let spread = dataMax - dataMin
        var step: Double = spread < 2 ? 0.5 : (spread < 5 ? 1 : 5)
        while true {
            let lo = (dataMin / step).rounded(.down) * step - step
            let hi = (dataMax / step).rounded(.up) * step + step
            let lines = Int(((hi - lo) / step).rounded()) + 1
            let next = tiers.firstIndex(of: step).flatMap { $0 + 1 < tiers.count ? tiers[$0 + 1] : nil }
            if lines <= 8 || next == nil { return WeightAxis(min: lo, max: hi, step: step) }
            step = next!
        }
    }
}

private struct ExerciseProgressChartCard: View {
    @Binding var isPresented: Bool
    let exerciseId: String
    let exerciseName: String

    @Environment(GampetooStore.self) private var store
    @State private var range: ChartRange = .threeMonths
    @State private var fullHistory: [ExerciseHistoryPoint] = []

    private static let line = Color(red: 0xC0 / 255, green: 0x84 / 255, blue: 0xFC / 255)
    private var calendar: CalendarPreference {
        store.nutritionEngine.getCalendarPreference(username: store.currentUsername ?? "")
    }

    private var points: [ExerciseHistoryPoint] {
        guard let days = range.days else { return fullHistory }
        let cutoff = DateUtility.toLocalDateString(Date().addingTimeInterval(-Double(days) * 86400))
        return fullHistory.filter { $0.date >= cutoff }
    }

    var body: some View {
        let maxWeight = fullHistory.map(\.heaviestWeight).max()
        let totalVolume = fullHistory.reduce(0) { $0 + $1.volume }
        VStack(spacing: 16) {
            Text("نمودار پیشرفت \(exerciseName)")
                .font(GampetooFont.font(size: 18, weight: .bold))
                .foregroundStyle(.white)

            HStack(spacing: 0) {
                ForEach(ChartRange.allCases, id: \.self) { r in
                    Button { range = r } label: {
                        Text(r.label)
                            .font(GampetooFont.font(size: 12, weight: .medium))
                            .foregroundStyle(range == r ? .white : Color.white.opacity(0.6))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(range == r ? Color.white.opacity(0.15) : .clear))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(4)
            .gampetooGlassChip(cornerRadius: 20)

            chart.frame(height: 224)

            HStack(spacing: 12) {
                statChip("بیشترین وزنه", maxWeight.map { "\(ExerciseSetFormat.fa($0))kg" } ?? "—")
                statChip("مجموع حجم جابه‌جا‌شده", "\(ExerciseSetFormat.fa(totalVolume))kg")
            }

            TrainingGhostButton(title: "بستن") { isPresented = false }
        }
        .onAppear { reload() }
    }

    private func reload() {
        guard let username = store.currentUsername else { return }
        fullHistory = ExerciseSetLogEngine(store: store.kvStore).getExerciseHistory(exerciseId, username: username)
    }

    private func statChip(_ title: String, _ value: String) -> some View {
        VStack(spacing: 4) {
            Text(title).font(GampetooFont.font(size: 12)).foregroundStyle(Color.white.opacity(0.6))
            Text(value).font(GampetooFont.font(size: 18, weight: .bold)).foregroundStyle(.white)
        }
        .frame(maxWidth: .infinity)
        .padding(12)
        .gampetooGlassChip(cornerRadius: 16)
    }

    @ViewBuilder private var chart: some View {
        let pts = points
        if pts.isEmpty {
            Text("هنوز داده‌ای برای این بازه ثبت نشده")
                .font(GampetooFont.font(size: 14))
                .foregroundStyle(Color.white.opacity(0.5))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            GeometryReader { geo in
                let axis = WeightAxis.compute(pts.map(\.heaviestWeight))
                let left: CGFloat = 10, right: CGFloat = 42, top: CGFloat = 14, bottom: CGFloat = 26
                let w = geo.size.width, h = geo.size.height
                let plotW = max(0, w - left - right), plotH = max(0, h - top - bottom)
                let xFor: (Int) -> CGFloat = { i in
                    pts.count <= 1 ? left + plotW / 2 : left + CGFloat(i) / CGFloat(pts.count - 1) * plotW
                }
                let yFor: (Double) -> CGFloat = { v in
                    axis.max == axis.min ? top + plotH / 2
                        : top + plotH - CGFloat((v - axis.min) / (axis.max - axis.min)) * plotH
                }
                let grid: [Double] = {
                    var out: [Double] = []
                    var v = axis.min
                    while v <= axis.max + 1e-9 { out.append((v * 100).rounded() / 100); v += axis.step }
                    return out
                }()
                let stride = max(1, Int((Double(pts.count) / 6).rounded(.up)))

                ZStack(alignment: .topLeading) {
                    ForEach(grid, id: \.self) { value in
                        Path { p in
                            p.move(to: CGPoint(x: left, y: yFor(value)))
                            p.addLine(to: CGPoint(x: w - right, y: yFor(value)))
                        }
                        .stroke(Color.white.opacity(0.12), lineWidth: 1)
                        Text(ExerciseSetFormat.fa(value))
                            .font(GampetooFont.font(size: 10))
                            .foregroundStyle(Color.white.opacity(0.55))
                            .position(x: w - 4 - 14, y: yFor(value))
                    }
                    if pts.count > 1 {
                        Path { p in
                            for (i, pt) in pts.enumerated() {
                                let point = CGPoint(x: xFor(i), y: yFor(pt.heaviestWeight))
                                i == 0 ? p.move(to: point) : p.addLine(to: point)
                            }
                        }
                        .stroke(Self.line, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    }
                    ForEach(Array(pts.enumerated()), id: \.offset) { i, pt in
                        Circle().stroke(Self.line, lineWidth: 2.5)
                            .frame(width: 8, height: 8)
                            .position(x: xFor(i), y: yFor(pt.heaviestWeight))
                    }
                    ForEach(Array(pts.enumerated()).filter { $0.offset % stride == 0 }, id: \.offset) { i, pt in
                        Text(dayLabel(pt.date))
                            .font(GampetooFont.font(size: 10))
                            .foregroundStyle(Color.white.opacity(0.55))
                            .position(x: xFor(i), y: h - 8)
                    }
                }
            }
            .environment(\.layoutDirection, .leftToRight)
        }
    }

    private func dayLabel(_ iso: String) -> String {
        guard let d = DateUtility.isoToLocalDate(iso) else { return "" }
        return WeeklyScheduleBuilder.displayDayNumber(d, calendar: calendar)
    }
}
