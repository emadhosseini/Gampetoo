import SwiftUI
import GampetooCore

/// Port of `src/pages/BodyMeasurementsPage.tsx`: header "اندازه‌ها", body-shape silhouette card, the combined
/// percent-change overview chart, and a 3-per-row grid of the eight measurement tiles (tap = drill into that metric).
/// Plain content with web page padding (`px-5 pb-5 pt-10`); the host supplies scrolling.
///
/// ```swift
/// BodyMeasurementsView(onBack: { pop() }, onOpenType: { type in push(.bodyMeasurementDetail(type)) })
/// ```
public struct BodyMeasurementsView: View {
    @Environment(GampetooStore.self) private var store
    let onBack: () -> Void
    let onOpenType: (MeasurementType) -> Void

    public init(onBack: @escaping () -> Void, onOpenType: @escaping (MeasurementType) -> Void) {
        self.onBack = onBack
        self.onOpenType = onOpenType
    }

    private var username: String { store.currentUsername ?? "" }
    private var measurements: BodyMeasurementsEngine { BodyMeasurementsEngine(store: store.kvStore) }

    public var body: some View { content }

    private var content: some View {
        _ = store.revision
        let engine = measurements
        let entries = engine.getMeasurementLog(username: username)
        let weight = WeightEngine(store: store.kvStore).getWeightLog(username: username)
            .map { MeasurementPoint(date: $0.date, value: $0.weight) }
        let calendar = UserProfileEngine(store: store.kvStore).getCalendarPreference(username: username)
        let hasChange = engine.hasBodyShapeChange(username: username)
        let hasShape = engine.hasAnyBodyShapeData(username: username)
        let shape = BodyShapeEngine.getBodyShapeValues(store: store.kvStore, username: username)
        let baseline = hasChange ? BodyShapeEngine.getBodyShapeBaselineValues(store: store.kvStore, username: username) : nil

        return VStack(spacing: 16) {
            BodyPageHeader(title: "اندازه‌ها", titleSize: 18, onBack: onBack)

            VStack(spacing: 4) {
                Text("شکل بدن")
                    .font(GampetooFont.font(size: 14, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.7))
                Text(hasChange ? "خط‌چین: شروع تراکینگ — پررنگ: الان" : "تقریبی، بر اساس آخرین اندازه‌های ثبت‌شده")
                    .font(GampetooFont.font(size: 11))
                    .foregroundStyle(Color.white.opacity(0.4))
                    .multilineTextAlignment(.center)

                ZStack {
                    Ellipse()
                        .fill(RadialGradient(
                            colors: [Color(red: 250 / 255, green: 234 / 255, blue: 92 / 255).opacity(0.16), .clear],
                            center: .center, startRadius: 0, endRadius: 100))
                        .blur(radius: 40)
                    BodySilhouetteView(values: shape, baselineValues: baseline)
                }
                .frame(maxWidth: 288)
                .frame(height: 192)
                .padding(.top, 8)

                if !hasShape {
                    Text("برای دیدن شکل واقعی بدنت، اندازه‌هات رو از پایین ثبت کن")
                        .font(GampetooFont.font(size: 11))
                        .lineSpacing(20 - 11 * 1.6)
                        .foregroundStyle(Color.white.opacity(0.45))
                        .multilineTextAlignment(.center)
                        .padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(16)
            .gampetooGlassPanel(cornerRadius: 16)

            BodyMeasurementsOverviewChartView(entries: entries, weight: weight, calendar: calendar)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                ForEach(MeasurementType.allCases, id: \.self) { type in
                    let value = engine.getLatestValue(type, username: username)
                    Button { onOpenType(type) } label: {
                        VStack(spacing: 4) {
                            Text(type.labelFa)
                                .font(GampetooFont.font(size: 12, weight: .bold))
                                .foregroundStyle(.white)
                                .multilineTextAlignment(.center)
                                .lineSpacing(0)
                            Text(value.map { "\(BodyFormat.fa($0)) سانتی‌متر" } ?? "ثبت نشده")
                                .font(GampetooFont.font(size: 11))
                                .foregroundStyle(Color.white.opacity(0.5))
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 12)
                        .gampetooGlassPanel(cornerRadius: 16)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(GampetooPressScaleStyle())
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 40)
        .padding(.bottom, 20)
    }
}

// MARK: - Overview chart

/// Port of `BodyMeasurementsOverviewChart.tsx`: weight + eight measurements as percent change from each series' first
/// logged value in the window (ماه / ۶ ماه / سال), legend chips toggle series. Drawn on a 343x200 logical canvas scaled to
/// the card width, geometry identical to the web SVG.
struct BodyMeasurementsOverviewChartView: View {
    let entries: [MeasurementEntry]
    let weight: [MeasurementPoint]
    let calendar: CalendarPreference

    @State private var range: OverviewRange = .month
    @State private var selected: Set<String> = Set(BodyOverviewChart.seriesKeys)
    @Namespace private var rangeNS

    private static let viewW = 343.0, viewH = 200.0
    private static let pad = (top: 14.0, right: 34.0, bottom: 20.0, left: 8.0)

    var body: some View {
        let series = BodyOverviewChart.buildSeries(entries: entries, weight: weight, range: range, calendar: calendar)
        let active = series.filter { selected.contains($0.key) && $0.hasData }

        VStack(spacing: 12) {
            Text("نمای کلی اندازه‌ها")
                .font(GampetooFont.font(size: 14, weight: .bold))
                .foregroundStyle(Color.white.opacity(0.7))

            rangePicker

            ZStack {
                Canvas { ctx, size in draw(ctx, size, series: series, active: active) }
                    .environment(\.layoutDirection, .leftToRight)
                    .aspectRatio(Self.viewW / Self.viewH, contentMode: .fit)
                if active.isEmpty {
                    Text("چیزی ثبت نشده")
                        .font(GampetooFont.font(size: 14))
                        .foregroundStyle(Color.white.opacity(0.5))
                }
            }

            BodyFlowLayout(spacing: 8, rtl: true) {
                ForEach(BodyOverviewChart.seriesKeys, id: \.self) { key in
                    legendChip(key)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .padding(16)
        .gampetooGlassPanel(cornerRadius: 16)
    }

    private var rangePicker: some View {
        HStack(spacing: 0) {
            ForEach(OverviewRange.allCases, id: \.self) { r in
                Button {
                    withAnimation(.spring(response: 0.322, dampingFraction: 0.82)) { range = r }
                } label: {
                    Text(r.labelFa)
                        .font(GampetooFont.font(size: 12, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background {
                            if range == r {
                                Capsule().fill(Color.white.opacity(0.15)).matchedGeometryEffect(id: "sel", in: rangeNS)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .gampetooGlassChip(cornerRadius: 22)
    }

    private func legendChip(_ key: String) -> some View {
        let on = selected.contains(key)
        return Button {
            if on { selected.remove(key) } else { selected.insert(key) }
        } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(on ? Color(bodyHex: BodyOverviewChart.colorHex(for: key)) : Color.white.opacity(0.25))
                    .frame(width: 8, height: 8)
                Text(BodyOverviewChart.label(for: key))
                    .font(GampetooFont.font(size: 11, weight: .medium))
                    .foregroundStyle(on ? Color.white : Color.white.opacity(0.4))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .gampetooGlassChip(cornerRadius: 14)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize, series: [OverviewSeries], active: [OverviewSeries]) {
        let s = size.width / Self.viewW
        let labels = series.first?.labels ?? []
        let all = active.flatMap { $0.points.compactMap { $0 } }
        let axis = BodyChartMath.computeYAxisRange(all + [0], rows: 5, minStep: 5)

        let plotL = Self.pad.left, plotR = Self.viewW - Self.pad.right
        let plotT = Self.pad.top, plotB = Self.viewH - Self.pad.bottom
        let plotW = max(0, plotR - plotL), plotH = max(0, plotB - plotT)

        func xFor(_ i: Int) -> Double {
            labels.count <= 1 ? plotL + plotW / 2 : plotL + Double(i) / Double(labels.count - 1) * plotW
        }
        func yFor(_ v: Double) -> Double {
            axis.max == axis.min ? plotT + plotH / 2 : plotB - (v - axis.min) / (axis.max - axis.min) * plotH
        }
        func pt(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x * s, y: y * s) }
        let gray = Color.white.opacity(0.55)

        var grid: [Double] = []
        var v = axis.min
        while v <= axis.max + 1e-9 { grid.append((v * 100).rounded() / 100); v += axis.stepSize }

        for g in grid {
            var line = Path()
            line.move(to: pt(plotL, yFor(g))); line.addLine(to: pt(plotR, yFor(g)))
            ctx.stroke(line, with: .color(Color.white.opacity(g == 0 ? 0.25 : 0.10)), lineWidth: 1 * s)
            let text = "\(g > 0 ? "+" : "")\(BodyFormat.fa(g))٪"
            ctx.draw(Text(text).font(GampetooFont.font(size: 9 * s)).foregroundColor(gray),
                     at: pt(Self.viewW - 2, yFor(g)), anchor: UnitPoint(x: 1, y: 0.5))
        }

        for sr in active {
            let readings = sr.points.enumerated().compactMap { i, p in p.map { (i, $0) } }
            guard !readings.isEmpty else { continue }
            let color = Color(bodyHex: BodyOverviewChart.colorHex(for: sr.key))
            if readings.count > 1 {
                var path = Path()
                for (n, r) in readings.enumerated() {
                    let p = pt(xFor(r.0), yFor(r.1))
                    if n == 0 { path.move(to: p) } else { path.addLine(to: p) }
                }
                ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 2 * s, lineCap: .round, lineJoin: .round))
            }
            for r in readings {
                let c = pt(xFor(r.0), yFor(r.1))
                ctx.stroke(Path(ellipseIn: CGRect(x: c.x - 3 * s, y: c.y - 3 * s, width: 6 * s, height: 6 * s)),
                           with: .color(color), lineWidth: 2 * s)
            }
        }

        let stride = labels.count <= 7 ? 1 : max(1, Int((Double(labels.count) / 6).rounded(.up)))
        for i in labels.indices where i % stride == 0 {
            ctx.draw(Text(labels[i]).font(GampetooFont.font(size: 9 * s)).foregroundColor(gray),
                     at: pt(xFor(i), Self.viewH - 4), anchor: UnitPoint(x: 0.5, y: 1))
        }
    }
}

/// `flex flex-wrap justify-center`: rows wrap at the proposed width, each row centred; items flow right-to-left when `rtl`.
struct BodyFlowLayout: Layout {
    var spacing: CGFloat
    var rtl: Bool

    private func rows(_ subviews: Subviews, width: CGFloat) -> [[Int]] {
        var rows: [[Int]] = [[]]
        var x: CGFloat = 0
        for (i, sv) in subviews.enumerated() {
            let w = sv.sizeThatFits(.unspecified).width
            if x > 0 && x + w > width { rows.append([]); x = 0 }
            rows[rows.count - 1].append(i)
            x += w + spacing
        }
        return rows
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let rs = rows(subviews, width: width)
        var h: CGFloat = 0
        for r in rs { h += (r.map { subviews[$0].sizeThatFits(.unspecified).height }.max() ?? 0) }
        h += spacing * CGFloat(max(0, rs.count - 1))
        return CGSize(width: proposal.width ?? 0, height: h)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for r in rows(subviews, width: bounds.width) {
            let sizes = r.map { subviews[$0].sizeThatFits(.unspecified) }
            let rowW = sizes.reduce(0) { $0 + $1.width } + spacing * CGFloat(max(0, r.count - 1))
            let rowH = sizes.map(\.height).max() ?? 0
            var x = rtl ? bounds.midX + rowW / 2 : bounds.midX - rowW / 2
            for (n, i) in r.enumerated() {
                let sz = sizes[n]
                if rtl { x -= sz.width }
                subviews[i].place(at: CGPoint(x: x, y: y + (rowH - sz.height) / 2), proposal: ProposedViewSize(sz))
                x += rtl ? -spacing : sz.width + spacing
            }
            y += rowH + spacing
        }
    }
}
