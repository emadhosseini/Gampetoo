import SwiftUI
import GampetooCore

extension Color {
    init(statHex hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

private let statTargetColor = Color(statHex: 0xF87171)

/// The shared line / bar chart of `StatChartPage.tsx`, drawn with `Canvas` following the chart.js options the web
/// passes (10pt white ticks, 12% white gridlines, `offset: true` slots, tension 0.3, 4pt bar radius, 26pt max bar).
/// Time runs left to right regardless of the page's RTL direction, as on the web canvas.
struct StatStandardChart: View {
    let points: [StatBucket]
    let range: StatRangeKey
    let kind: StatChartKind
    let axis: YAxisRange
    let color: Color
    let negativeColor: Color
    let signedBars: Bool
    let targetValue: Double?
    let targetLabel: String
    let unitLabel: String
    let valuePrecision: Int

    @State private var selected: Int?

    private struct Layout {
        var plot: CGRect
        var axis: YAxisRange
        var count: Int
        var slot: CGFloat { plot.width / CGFloat(max(count, 1)) }
        func x(_ i: Int) -> CGFloat { plot.minX + slot * (CGFloat(i) + 0.5) }
        func y(_ v: Double) -> CGFloat {
            let span = axis.max - axis.min
            guard span > 0 else { return plot.midY }
            return plot.maxY - CGFloat((v - axis.min) / span) * plot.height
        }
    }

    private static let labelFont = UIFont(name: "Vazirmatn-Regular", size: 10) ?? .systemFont(ofSize: 10)

    private static func textWidth(_ s: String) -> CGFloat {
        ceil((s as NSString).size(withAttributes: [.font: labelFont]).width)
    }

    private func layout(in size: CGSize) -> Layout {
        let widest = axis.tickValues.map { Self.textWidth(StatFormat.number($0)) }.max() ?? 0
        // Label + ticks.padding (3) + grid.tickLength (8); x axis = 12pt line + 3 + 8.
        let left = widest + 11
        let plot = CGRect(x: left, y: 6, width: max(1, size.width - left), height: max(1, size.height - 6 - 23))
        return Layout(plot: plot, axis: axis, count: points.count)
    }

    var body: some View {
        GeometryReader { geo in
            let l = layout(in: geo.size)
            ZStack(alignment: .topLeading) {
                Canvas { ctx, size in
                    drawAxes(ctx, size: size, l: l)
                    if kind == .bar { drawBars(ctx, l: l) } else { drawLine(ctx, l: l) }
                    drawTarget(ctx, l: l)
                }
                if let i = selected, points.indices.contains(i), let value = points[i].value {
                    tooltip(index: i, value: value, l: l, size: geo.size)
                }
            }
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { tap in
                selected = hitTest(tap.location, l: l)
            })
        }
        .environment(\.layoutDirection, .leftToRight)
        .onChange(of: points) { _, _ in selected = nil }
    }

    private func drawAxes(_ ctx: GraphicsContext, size: CGSize, l: Layout) {
        let grid = Color.white.opacity(0.12)
        for tick in axis.tickValues {
            let y = l.y(tick)
            var line = Path()
            line.move(to: CGPoint(x: l.plot.minX - 8, y: y))
            line.addLine(to: CGPoint(x: l.plot.maxX, y: y))
            ctx.stroke(line, with: .color(grid), lineWidth: 1)
            let text = Text(StatFormat.number(tick)).font(GampetooFont.font(size: 10)).foregroundColor(.white)
            ctx.draw(text, at: CGPoint(x: l.plot.minX - 11, y: y), anchor: .trailing)
        }

        // Week keeps all seven labels; other ranges skip labels that would collide (chart.js autoSkip).
        var stride = 1
        if range != .week, l.count > 0 {
            let widest = points.map { Self.textWidth($0.label) }.max() ?? 0
            let fits = max(1, Int(l.plot.width / (widest + 6)))
            stride = max(1, Int((Double(l.count) / Double(fits)).rounded(.up)))
        }
        for i in points.indices where i % stride == 0 {
            let text = Text(points[i].label).font(GampetooFont.font(size: 10)).foregroundColor(.white)
            ctx.draw(text, at: CGPoint(x: l.x(i), y: size.height - 6), anchor: .center)
        }
    }

    private func drawLine(_ ctx: GraphicsContext, l: Layout) {
        var runs: [[CGPoint]] = []
        var run: [CGPoint] = []
        for (i, p) in points.enumerated() {
            if let v = p.value {
                run.append(CGPoint(x: l.x(i), y: l.y(v)))
            } else if !run.isEmpty {
                runs.append(run)
                run = []
            }
        }
        if !run.isEmpty { runs.append(run) }

        let base = l.y(min(max(0, axis.min), axis.max))
        for pts in runs where pts.count > 1 {
            let curve = Self.spline(pts, tension: 0.3, area: l.plot)
            var fill = curve
            fill.addLine(to: CGPoint(x: pts[pts.count - 1].x, y: base))
            fill.addLine(to: CGPoint(x: pts[0].x, y: base))
            fill.closeSubpath()
            ctx.fill(fill, with: .color(color.opacity(38.0 / 255)))
            ctx.stroke(curve, with: .color(color), style: StrokeStyle(lineWidth: 3, lineJoin: .round))
        }
        let r: CGFloat = range == .month ? 2 : 3
        for p in runs.flatMap({ $0 }) {
            let dot = Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
            ctx.fill(dot, with: .color(color))
            ctx.stroke(dot, with: .color(.black.opacity(0.1)), lineWidth: 1)
        }
    }

    /// chart.js `splineCurve` control points (with its default capping to the chart area).
    private static func spline(_ pts: [CGPoint], tension t: CGFloat, area: CGRect) -> Path {
        var cps: [(prev: CGPoint, next: CGPoint)] = []
        func cap(_ p: CGPoint) -> CGPoint {
            CGPoint(x: min(max(p.x, area.minX), area.maxX), y: min(max(p.y, area.minY), area.maxY))
        }
        for i in pts.indices {
            let a = pts[max(i - 1, 0)], b = pts[i], c = pts[min(i + 1, pts.count - 1)]
            let d01 = hypot(b.x - a.x, b.y - a.y), d12 = hypot(c.x - b.x, c.y - b.y)
            let sum = d01 + d12
            let fa = sum > 0 ? t * d01 / sum : 0, fb = sum > 0 ? t * d12 / sum : 0
            cps.append((
                cap(CGPoint(x: b.x - fa * (c.x - a.x), y: b.y - fa * (c.y - a.y))),
                cap(CGPoint(x: b.x + fb * (c.x - a.x), y: b.y + fb * (c.y - a.y)))
            ))
        }
        var path = Path()
        path.move(to: pts[0])
        for i in 1..<pts.count {
            path.addCurve(to: pts[i], control1: cps[i - 1].next, control2: cps[i].prev)
        }
        return path
    }

    private func barRect(_ i: Int, _ v: Double, l: Layout) -> CGRect {
        let w = min(26, l.slot * 0.85 * 0.8)
        let y0 = l.y(min(max(0, axis.min), axis.max)), y1 = l.y(v)
        return CGRect(x: l.x(i) - w / 2, y: min(y0, y1), width: w, height: abs(y1 - y0))
    }

    private func drawBars(_ ctx: GraphicsContext, l: Layout) {
        for (i, p) in points.enumerated() {
            guard let v = p.value else { continue }
            let rect = barRect(i, v, l: l)
            guard rect.height > 0 else { continue }
            let r = min(4, rect.width / 2, signedBars ? rect.height / 2 : rect.height)
            let bottom: CGFloat = signedBars ? r : 0
            let shape = UnevenRoundedRectangle(
                topLeadingRadius: r, bottomLeadingRadius: bottom, bottomTrailingRadius: bottom, topTrailingRadius: r)
            ctx.fill(shape.path(in: rect), with: .color(signedBars && v < 0 ? negativeColor : color))
        }
    }

    private func drawTarget(_ ctx: GraphicsContext, l: Layout) {
        guard let t = targetValue, !points.isEmpty else { return }
        var line = Path()
        line.move(to: CGPoint(x: l.x(0), y: l.y(t)))
        line.addLine(to: CGPoint(x: l.x(points.count - 1), y: l.y(t)))
        ctx.stroke(line, with: .color(statTargetColor), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
    }

    private func hitTest(_ location: CGPoint, l: Layout) -> Int? {
        guard l.count > 0, location.x >= l.plot.minX, location.x <= l.plot.maxX else { return nil }
        let i = min(l.count - 1, Int((location.x - l.plot.minX) / l.slot))
        guard let v = points[i].value else { return nil }
        if kind == .bar {
            return barRect(i, v, l: l).insetBy(dx: -4, dy: -8).contains(location) ? i : nil
        }
        return abs(location.y - l.y(v)) <= 16 ? i : nil
    }

    private func tooltip(index i: Int, value: Double, l: Layout, size: CGSize) -> some View {
        let text = "\(StatFormat.fixed(value, precision: valuePrecision)) \(unitLabel)"
        let width: CGFloat = 132
        let x = min(max(l.x(i), width / 2), size.width - width / 2)
        let y = max(34, l.y(value) - 38)
        return VStack(spacing: 4) {
            Text(points[i].label).font(GampetooFont.font(size: 12, weight: .bold))
            Text(text).font(GampetooFont.font(size: 12))
            if let targetValue {
                Text("\(targetLabel): \(StatFormat.fixed(targetValue, precision: valuePrecision)) \(unitLabel)")
                    .font(GampetooFont.font(size: 10))
                    .foregroundStyle(statTargetColor)
            }
        }
        .foregroundStyle(.white)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(6)
        .frame(width: width)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.black.opacity(0.8)))
        .position(x: x, y: y)
        .allowsHitTesting(false)
    }
}

/// Port of `WeightChart.tsx`: smart-zoom axis, one polyline through the real readings only, hollow rings,
/// dashed goal line pinned to the edge when the target is outside the axis.
public struct GampetooWeightChart: View {
    let points: [StatBucket]
    let targetValue: Double?

    public init(points: [StatBucket], targetValue: Double? = nil) {
        self.points = points
        self.targetValue = targetValue
    }

    private static let line = Color(statHex: 0xC084FC)
    private static let lineWidth: CGFloat = 2.5
    private static let pointRadius: CGFloat = 4
    private static let maxXLabels = 6

    public var body: some View {
        Canvas { ctx, size in
            draw(ctx, size: size)
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private func draw(_ ctx: GraphicsContext, size: CGSize) {
        let readings: [(index: Int, value: Double)] = points.enumerated().compactMap { i, p in
            p.value.map { (i, $0) }
        }
        guard size.width > 0, size.height > 0, !readings.isEmpty else { return }
        let axis = WeightChartAxis.compute(readings.map(\.value))

        let left: CGFloat = 10, right = size.width - 42, top: CGFloat = 14, bottom = size.height - 26
        let plotW = max(0, right - left), plotH = max(0, bottom - top)

        func x(_ index: Int) -> CGFloat {
            points.count <= 1 ? left + plotW / 2 : left + CGFloat(index) / CGFloat(points.count - 1) * plotW
        }
        func y(_ value: Double) -> CGFloat {
            axis.max == axis.min ? top + plotH / 2 : bottom - CGFloat((value - axis.min) / (axis.max - axis.min)) * plotH
        }
        func segment(_ a: CGPoint, _ b: CGPoint) -> Path {
            var p = Path()
            p.move(to: a)
            p.addLine(to: b)
            return p
        }
        let labelColor = Color.white.opacity(0.55)

        for v in WeightChartAxis.gridValues(axis) {
            ctx.stroke(segment(CGPoint(x: left, y: y(v)), CGPoint(x: right, y: y(v))),
                       with: .color(.white.opacity(0.12)), lineWidth: 1)
            ctx.draw(Text(StatFormat.number(v)).font(GampetooFont.font(size: 10)).foregroundColor(labelColor),
                     at: CGPoint(x: size.width - 4, y: y(v)), anchor: .trailing)
        }

        let stride = points.count <= 7 ? 1 : max(1, Int((Double(points.count) / Double(Self.maxXLabels)).rounded(.up)))
        let labelIndexes = points.indices.filter { $0 % stride == 0 }
        for i in labelIndexes {
            ctx.stroke(segment(CGPoint(x: x(i), y: top), CGPoint(x: x(i), y: bottom)),
                       with: .color(.white.opacity(0.08)), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
        }

        if let target = targetValue {
            let pinTop = target > axis.max, pinBottom = target < axis.min
            let ty = pinTop ? top : (pinBottom ? bottom : y(target))
            let red = statTargetColor
            ctx.stroke(segment(CGPoint(x: left, y: ty), CGPoint(x: right, y: ty)),
                       with: .color(red), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
            if pinTop || pinBottom {
                // The web places the text baseline at targetY + 12 / targetY - 6.
                ctx.draw(Text("هدف: \(StatFormat.number(target))").font(GampetooFont.font(size: 10, weight: .bold)).foregroundColor(red),
                         at: CGPoint(x: left + 4, y: pinTop ? ty + 15 : ty - 3), anchor: .bottomLeading)
            }
        }

        if readings.count > 1 {
            var path = Path()
            path.move(to: CGPoint(x: x(readings[0].index), y: y(readings[0].value)))
            for r in readings.dropFirst() { path.addLine(to: CGPoint(x: x(r.index), y: y(r.value))) }
            ctx.stroke(path, with: .color(Self.line),
                       style: StrokeStyle(lineWidth: Self.lineWidth, lineCap: .round, lineJoin: .round))
        }
        for r in readings {
            let rect = CGRect(x: x(r.index) - Self.pointRadius, y: y(r.value) - Self.pointRadius,
                              width: Self.pointRadius * 2, height: Self.pointRadius * 2)
            ctx.stroke(Path(ellipseIn: rect), with: .color(Self.line), lineWidth: Self.lineWidth)
        }

        for i in labelIndexes {
            // SVG baseline at height - 8; anchor the text box's bottom ~3pt lower for the descender.
            ctx.draw(Text(points[i].label).font(GampetooFont.font(size: 10)).foregroundColor(labelColor),
                     at: CGPoint(x: x(i), y: size.height - 5), anchor: .bottom)
        }
    }
}
