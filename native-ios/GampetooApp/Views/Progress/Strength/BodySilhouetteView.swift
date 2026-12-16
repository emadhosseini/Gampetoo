import SwiftUI
import GampetooCore

/// Port of `BodySilhouette.tsx`: one closed Catmull-Rom path (+ head circle) in a 440x480 viewBox,
/// scaled `xMidYMid meet`. Geometry comes from `BodyShapeEngine.outline` (identical math to the TSX,
/// coordinates rounded to 1 decimal like the web's path string). Shape changes animate over 0.5s
/// easeInOut by interpolating the 8 measurements (web interpolates path control points; visually equivalent).
struct BodyMeasurementVector: VectorArithmetic {
    /// One value per `BodyShapeRegion.allCases`.
    var values = SIMD8<Double>(repeating: 0)

    static var zero: Self { Self() }
    static func + (a: Self, b: Self) -> Self { Self(values: a.values + b.values) }
    static func - (a: Self, b: Self) -> Self { Self(values: a.values - b.values) }
    mutating func scale(by rhs: Double) { values *= rhs }
    var magnitudeSquared: Double { (values * values).sum() }
}

struct BodySilhouetteShape: Shape {
    var vector: BodyMeasurementVector

    init(values: BodyShapeValues) {
        var v = BodyMeasurementVector()
        for (i, r) in BodyShapeRegion.allCases.enumerated() { v.values[i] = values[r] ?? BodyShapeEngine.referenceCm[r]! }
        vector = v
    }

    var animatableData: BodyMeasurementVector {
        get { vector }
        set { vector = newValue }
    }

    private var values: BodyShapeValues {
        var v: BodyShapeValues = [:]
        for (i, r) in BodyShapeRegion.allCases.enumerated() { v[r] = vector.values[i] }
        return v
    }

    func path(in rect: CGRect) -> Path {
        let s = min(rect.width / BodyShapeEngine.viewBoxWidth, rect.height / BodyShapeEngine.viewBoxHeight)
        let ox = rect.minX + (rect.width - BodyShapeEngine.viewBoxWidth * s) / 2
        let oy = rect.minY + (rect.height - BodyShapeEngine.viewBoxHeight * s) / 2
        func pt(_ p: (Double, Double)) -> CGPoint { CGPoint(x: ox + p.0 * s, y: oy + p.1 * s) }
        let o = BodyShapeEngine.outline(values)
        var path = Path()
        path.move(to: pt(o.start))
        for c in o.curves { path.addCurve(to: pt(c.2), control1: pt(c.0), control2: pt(c.1)) }
        path.closeSubpath()
        return path
    }
}

/// `<BodySilhouette values baselineValues? />`. Fill `rgb(255 255 255 / 20%)`; the optional ghost outline is
/// stroke white 40%, width 2, dash `5 4`, round join (in viewBox units, scaled with the figure).
struct BodySilhouetteView: View {
    var values: BodyShapeValues
    var baselineValues: BodyShapeValues? = nil

    private static let fill = Color.white.opacity(0.20)
    private static let ghost = Color.white.opacity(0.40)

    var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.width / BodyShapeEngine.viewBoxWidth, geo.size.height / BodyShapeEngine.viewBoxHeight)
            let ox = (geo.size.width - BodyShapeEngine.viewBoxWidth * s) / 2
            let oy = (geo.size.height - BodyShapeEngine.viewBoxHeight * s) / 2
            ZStack {
                if let baselineValues {
                    BodySilhouetteShape(values: baselineValues)
                        .stroke(Self.ghost, style: StrokeStyle(lineWidth: 2 * s, lineJoin: .round, dash: [5 * s, 4 * s]))
                }
                BodySilhouetteShape(values: values)
                    .fill(Self.fill)
                Circle()
                    .fill(Self.fill)
                    .frame(width: BodyShapeEngine.headRadius * 2 * s, height: BodyShapeEngine.headRadius * 2 * s)
                    .position(x: ox + BodyShapeEngine.headCenter.x * s, y: oy + BodyShapeEngine.headCenter.y * s)
            }
            .animation(.easeInOut(duration: 0.5), value: values.map { "\($0.key.rawValue)\($0.value)" }.sorted())
        }
    }
}
