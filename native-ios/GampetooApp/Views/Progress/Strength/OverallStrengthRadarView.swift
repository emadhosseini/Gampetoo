import SwiftUI
import GampetooCore

private func strengthFa(_ v: Int) -> String {
    let fa: [Character] = ["۰", "۱", "۲", "۳", "۴", "۵", "۶", "۷", "۸", "۹"]
    return String(String(v).map { c in
        if let d = c.wholeNumberValue, c.isASCII { return fa[d] }
        return c
    })
}

/// Recharts v3 radius-axis ticks for `domain=[0,'dataMax'] tickCount=5 allowDecimals=false` (getTickValuesFixedDomain, adaptive step).
enum RadarAxisMath {
    static func ticks(max: Int) -> [Int] {
        guard max > 0 else { return [0] }
        let rough = Double(max) / 4
        let digitCount = Int((log10(rough)).rounded(.down)) + 1
        let dcv = pow(10.0, Double(digitCount))
        let ratioScale = digitCount != 1 ? 0.05 : 0.1
        let amend = ((rough / dcv) / ratioScale - 1e-9).rounded(.up) * ratioScale
        let step = Swift.max(1, (amend * dcv - 1e-9).rounded(.up))
        var values: [Int] = []
        var v = 0.0
        while v < Double(max) { values.append(Int(v.rounded())); v += step }
        values.append(max)
        if values.count > 1, values[values.count - 1] == values[values.count - 2] { values.removeLast() }
        return values
    }
}

/// Port of `OverallStrengthRadar.tsx`: score header, level badge/progress, Recharts radar (240pt tall, outerRadius 70%),
/// and the "تحلیل هوشمند گامپتو" insight card. Purely presentational.
struct OverallStrengthRadarView: View {
    let data: StrengthDashboardData

    static let radarColor = Color(red: 0xC0 / 255, green: 0x84 / 255, blue: 0xFC / 255)   // #C084FC
    static let gridColor = Color(red: 0x3F / 255, green: 0x3F / 255, blue: 0x46 / 255)    // #3f3f46
    static let zinc400 = Color(red: 0xA1 / 255, green: 0xA1 / 255, blue: 0xAA / 255)
    static let zinc800 = Color(red: 0x27 / 255, green: 0x27 / 255, blue: 0x2A / 255)

    var body: some View {
        VStack(spacing: 0) {
            header
            RadarChartCanvas(points: data.chartData)
                .frame(height: 240)          // h-60
                .padding(.top, 8)            // mt-2
            insightCard
        }
    }

    private var header: some View {
        VStack(spacing: 0) {
            // dir="ltr": smaller number left, bigger right.
            (Text(strengthFa(data.totalScore)).font(GampetooFont.font(size: 30, weight: .bold)).foregroundColor(.white)
             + Text(" ").font(GampetooFont.font(size: 30, weight: .bold))
             + Text("/ \(strengthFa(data.maxScore))").font(GampetooFont.font(size: 18, weight: .semibold)).foregroundColor(.white.opacity(0.4)))
                .environment(\.layoutDirection, .leftToRight)

            Text("مجموع امتیاز قدرت")
                .font(GampetooFont.font(size: 12))
                .foregroundColor(.white.opacity(0.5))

            HStack(spacing: 6) {
                Text(data.level.levelEmoji)
                Text("سطح \(data.level.levelName)")
            }
            .font(GampetooFont.font(size: 14, weight: .bold))
            .foregroundColor(.white)
            .padding(.horizontal, 12).padding(.vertical, 4)
            .gampetooGlassChip(cornerRadius: 16)
            .padding(.top, 12)              // mt-3

            if let next = data.level.nextLevelName {
                Text("فقط \(strengthFa(data.level.pointsToNextLevel)) امتیاز تا سطح \(next) فاصله داری!")
                    .font(GampetooFont.font(size: 12))
                    .foregroundColor(Self.zinc400)
                    .padding(.top, 4)       // mt-1

                // dir="ltr" so the fill grows from the left.
                ZStack(alignment: .leading) {
                    Capsule().fill(Self.zinc800)
                    GeometryReader { geo in
                        Capsule().fill(GampetooColors.avocadoLime)
                            .frame(width: geo.size.width * CGFloat(data.level.levelProgressPercentage) / 100)
                    }
                }
                .frame(width: 160, height: 6)   // w-40 h-1.5
                .clipShape(Capsule())
                .animation(.timingCurve(0.25, 0.1, 0.25, 1, duration: 0.5), value: data.level.levelProgressPercentage)
                .environment(\.layoutDirection, .leftToRight)
                .padding(.top, 8)           // mt-2
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var insightCard: some View {
        VStack(alignment: .leading, spacing: 8) {   // space-y-2, p-4
            HStack(spacing: 8) {
                Image(systemName: "sparkles")       // lucide Sparkles
                    .font(.system(size: 16))
                    .foregroundColor(GampetooColors.avocadoYellow)
                Text("تحلیل هوشمند گامپتو")
                    .font(GampetooFont.font(size: 14, weight: .semibold))
                    .foregroundColor(.white)
            }
            Text(data.insight)
                .font(GampetooFont.font(size: 14))
                .lineSpacing(8)                     // leading-7 (28pt)
                .foregroundColor(.white.opacity(0.8))
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .gampetooGlassChip(cornerRadius: 16)
    }
}

/// Recharts RadarChart geometry: centre = box centre, outer radius = 70% of min(w,h)/2, 3 spokes at 90deg, -30deg, -150deg
/// (clockwise from top), polygon grid at each radius-axis tick, spokes to the outer radius, angle labels at outer radius + 8
/// (baseline at the point), radius-axis labels along the 90deg spoke, radar polygon fill 35% / stroke 2.
struct RadarChartCanvas: View {
    let points: [RadarStrengthPoint]

    /// SVG `text-anchor:start/end` swap under `direction: rtl` (the app root is RTL), so labels the chart anchors
    /// "start" extend leftwards. Set to false if the web build renders them left-to-right.
    static let rtlTextAnchorSwap = true

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let cx = w / 2, cy = h / 2
            let outer = min(w, h) / 2 * 0.7
            let n = max(points.count, 1)
            let angles = (0..<n).map { 90.0 - Double($0) * 360.0 / Double(n) }
            let dataMax = points.map(\.a).max() ?? 0
            let ticks = RadarAxisMath.ticks(max: dataMax)
            // d3 linear scale with a zero-width domain returns the range midpoint.
            let scale = Self.radiusScale(dataMax: dataMax, outer: outer)
            let polar = Self.polar(cx: cx, cy: cy)

            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in
                    // PolarGrid: polygons at tick radii + spokes
                    for t in ticks {
                        var p = Path()
                        for (i, a) in angles.enumerated() {
                            let pt = polar(scale(Double(t)), a)
                            i == 0 ? p.move(to: pt) : p.addLine(to: pt)
                        }
                        p.closeSubpath()
                        ctx.stroke(p, with: .color(OverallStrengthRadarView.gridColor), lineWidth: 1)
                    }
                    for a in angles {
                        var p = Path()
                        p.move(to: CGPoint(x: cx, y: cy)); p.addLine(to: polar(outer, a))
                        ctx.stroke(p, with: .color(OverallStrengthRadarView.gridColor), lineWidth: 1)
                    }
                    // Radar
                    var poly = Path()
                    for (i, pt) in points.enumerated() {
                        let q = polar(scale(Double(pt.a)), angles[i])
                        i == 0 ? poly.move(to: q) : poly.addLine(to: q)
                    }
                    poly.closeSubpath()
                    ctx.fill(poly, with: .color(OverallStrengthRadarView.radarColor.opacity(0.35)))
                    ctx.stroke(poly, with: .color(OverallStrengthRadarView.radarColor), style: StrokeStyle(lineWidth: 2, lineJoin: .round))
                }

                // Radius-axis tick labels (fontSize 10, white 40%), anchor start at (cx, cy - r).
                ForEach(Array(ticks.enumerated()), id: \.offset) { _, t in
                    label("\(t)", at: polar(scale(Double(t)), 90), anchor: .start, size: 10, color: .white.opacity(0.4))
                }
                // Angle-axis labels (fontSize 12, white) at outer radius + 8.
                ForEach(Array(points.enumerated()), id: \.offset) { i, p in
                    let c = cos(-angles[i] * .pi / 180)
                    let anchor: LabelAnchor = c > 1e-6 ? .start : (c < -1e-6 ? .end : .middle)
                    label("\(p.subject) \(strengthFa(p.percentage))٪", at: polar(outer + 8, angles[i]), anchor: anchor, size: 12, color: .white)
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight)   // physical (SVG) coordinates
    }

    private static func radiusScale(dataMax: Int, outer: CGFloat) -> (Double) -> Double {
        { v in dataMax > 0 ? v / Double(dataMax) * Double(outer) : Double(outer) * 0.5 }
    }

    private static func polar(cx: CGFloat, cy: CGFloat) -> (Double, Double) -> CGPoint {
        { r, deg in CGPoint(x: Double(cx) + r * cos(-deg * .pi / 180), y: Double(cy) + r * sin(-deg * .pi / 180)) }
    }

    enum LabelAnchor { case start, middle, end }

    /// Places a single-line label so its baseline sits at `at.y` and its horizontal anchor follows SVG text-anchor rules.
    private func label(_ s: String, at: CGPoint, anchor: LabelAnchor, size: CGFloat, color: Color) -> some View {
        var a = anchor
        if Self.rtlTextAnchorSwap { if anchor == .start { a = .end } else if anchor == .end { a = .start } }
        return Text(s)
            .font(GampetooFont.font(size: size))
            .foregroundColor(color)
            .fixedSize()
            .alignmentGuide(.leading) { d in a == .start ? 0 : (a == .middle ? d.width / 2 : d.width) }
            .alignmentGuide(.top) { d in d[.firstTextBaseline] }
            .offset(x: at.x, y: at.y)
    }
}
