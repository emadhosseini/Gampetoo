import SwiftUI
import GampetooCore

/// Port of `WeightDetailPage.tsx` (bleed-top route `/progress/weight`; present full-screen).
/// Owns its modals (weight log, target weight, history) and its own `.gampetooModalHost()`.
public struct WeightDetailView: View {
    @Environment(GampetooStore.self) private var store
    private let onBack: () -> Void

    @State private var targetOpen = false
    @State private var historyOpen = false
    @State private var weightOpen = false

    public init(onBack: @escaping () -> Void) {
        self.onBack = onBack
    }

    public var body: some View {
        let _ = store.revision
        let username = store.currentUsername ?? ""
        let engine = WeightEngine(store: store.kvStore)
        let entries = engine.getWeightLog(username: username)
        let current = engine.getLatestWeight(username: username)
        let target = engine.getTargetWeight(username: username)
        let height = UserProfileEngine(store: store.kvStore).getHeight(username: username)

        GampetooStatChartPage(
            title: "وزن",
            unitLabel: "کیلوگرم",
            color: Color(statHex: 0xFAEA5C),
            history: StatHistory.weightHistory(entries),
            minYStep: 1,
            valuePrecision: 2,
            onBack: onBack,
            onAdd: { weightOpen = true },
            addLabel: "افزودن وزن",
            targetValue: target,
            targetLabel: "وزن هدف",
            customChart: { points in AnyView(GampetooWeightChart(points: points, targetValue: target)) },
            defaultRange: .week,
            availableRanges: [.week, .month, .sixMonth, .year],
            showSummary: false,
            summaryLabels: StatSummaryLabels(day: "وزن فعلی", daily: "وزن روزانه", monthly: "میانگین ماهیانه")
        ) {
            VStack(spacing: 12) {
                Button { targetOpen = true } label: {
                    row(label: "وزن هدف", value: target.map { "\(StatFormat.number($0)) کیلوگرم" } ?? "بدون هدف") {
                        Circle().strokeBorder(Color(statHex: 0xF87171), lineWidth: 2)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Rectangle().fill(Color.white.opacity(0.1)).frame(height: 1)

                row(label: "وزن فعلی", value: current.map { "\(StatFormat.number($0)) کیلوگرم" } ?? "ثبت نشده") {
                    Circle().fill(Color(statHex: 0x60A5FA))
                }
            }
            .padding(20)
            .gampetooGlassPanel(cornerRadius: 24)

            StatBmiCard(weight: current, height: height)

            Button { historyOpen = true } label: {
                Text("مشاهده و ویرایش تاریخچه وزن")
                    .font(GampetooFont.font(size: 14, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.30), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .overlay {
            if weightOpen {
                WeightLogSheet(isPresented: $weightOpen, onSaved: {})
            }
        }
        .gampetooModal(isPresented: $targetOpen, title: "وزن هدف") {
            TargetWeightContent(onSaved: {}, onClose: { targetOpen = false })
        }
        .gampetooModal(isPresented: $historyOpen, title: "تاریخچه وزن") {
            WeightHistoryContent(onChange: {}, onClose: { historyOpen = false })
        }
        .gampetooModalHost()
    }

    private func row<Dot: View>(label: String, value: String, @ViewBuilder dot: () -> Dot) -> some View {
        HStack(spacing: 8) {
            dot().frame(width: 14, height: 14)
            Text(label)
            Spacer(minLength: 8)
            Text(value)
        }
        .font(GampetooFont.font(size: 16))
        .foregroundStyle(.white)
    }
}

/// Port of `BmiCard.tsx` on top of Core's `BmiCalculator`.
struct StatBmiCard: View {
    let weight: Double?
    let height: Double?

    private static func color(_ zone: BmiCalculator.Zone) -> Color {
        Color(statHex: UInt32(zone.colorHex, radix: 16) ?? 0xFFFFFF)
    }

    var body: some View {
        Group {
            if let weight, let height, height > 0 {
                card(BmiCalculator.bmi(weightKg: weight, heightCm: height))
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("BMI")
                        .font(GampetooFont.font(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                    Text(BmiCalculator.missingMessage(hasWeight: weight != nil, hasHeight: height != nil))
                        .font(GampetooFont.font(size: 14))
                        .foregroundStyle(.white.opacity(0.6))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(20)
        .gampetooGlassPanel(cornerRadius: 24)
    }

    private func card(_ bmi: Double) -> some View {
        let zone = BmiCalculator.zone(for: bmi)
        let zones = BmiCalculator.zones
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("BMI")
                Text(StatFormat.fixed(bmi, precision: 1))
            }
            .font(GampetooFont.font(size: 18, weight: .bold))
            .foregroundStyle(.white)

            Text(zone.label)
                .font(GampetooFont.font(size: 16, weight: .bold))
                .foregroundStyle(Self.color(zone))
                .padding(.top, 2)

            Rectangle().fill(Color.white.opacity(0.1)).frame(height: 1).padding(.top, 12)

            Text(zone.message)
                .font(GampetooFont.font(size: 14))
                .lineSpacing(3)
                .foregroundStyle(.white.opacity(0.6))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.top, 12)

            VStack(spacing: 0) {
                // Lowest zone at the right edge, values growing leftward: laid out in explicit LTR coordinates.
                GeometryReader { geo in
                    ForEach(Array(BmiCalculator.boundaries.enumerated()), id: \.offset) { i, value in
                        Text(StatFormat.fixed(value, precision: 1))
                            .font(GampetooFont.font(size: 12))
                            .foregroundStyle(.white.opacity(0.6))
                            .position(x: geo.size.width * (1 - CGFloat(i + 1) / CGFloat(zones.count)), y: 8)
                    }
                }
                .environment(\.layoutDirection, .leftToRight)
                .frame(height: 20)

                HStack(spacing: 4) {
                    ForEach(zones, id: \.label) { z in
                        Capsule().fill(Self.color(z)).frame(height: 8)
                    }
                }
                .overlay {
                    GeometryReader { geo in
                        Circle()
                            .fill(.white)
                            .overlay(Circle().strokeBorder(Self.color(zone), lineWidth: 2))
                            .frame(width: 14, height: 14)
                            .position(x: geo.size.width * (1 - CGFloat(BmiCalculator.bmiToPercent(bmi) / 100)),
                                      y: geo.size.height / 2)
                    }
                    .environment(\.layoutDirection, .leftToRight)
                }

                HStack(spacing: 4) {
                    ForEach(zones, id: \.label) { z in
                        Text(z.label)
                            .font(GampetooFont.font(size: 12))
                            .foregroundStyle(z == zone ? Self.color(z) : Color.white.opacity(0.55))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.top, 8)
            }
            .padding(.top, 16)
        }
    }
}
