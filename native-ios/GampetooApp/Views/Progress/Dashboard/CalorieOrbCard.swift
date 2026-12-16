import SwiftUI
import GampetooCore

/// Geometry + animation of the calorie orb (`CalorieOrbCard.tsx` SVG, viewBox 100x100).
enum CalorieOrbGeometry {
    static let waveAmplitude = 1.6
    static let waveLength = 36.0
    static let waveSamples = 20
    static let loopDuration = 2.6
    /// framer-motion keyframes: five phases spanning exactly one period, linearly interpolated.
    static let phases: [Double] = [0, 0.25, 0.5, 0.75, 1].map { $0 * waveLength }

    struct Bubble { let x: Double; let r: Double; let duration: Double; let delay: Double }
    static let bubbles = [
        Bubble(x: 28, r: 1.6, duration: 2.8, delay: 0),
        Bubble(x: 47, r: 1.1, duration: 2.2, delay: 0.7),
        Bubble(x: 65, r: 1.8, duration: 3.1, delay: 1.4),
        Bubble(x: 78, r: 1.2, duration: 2.5, delay: 0.3),
    ]

    static func waveOffset(x: Double, phase: Double) -> Double {
        waveAmplitude * sin((x + phase) / waveLength * 2 * .pi)
    }

    /// `y` of the surface at sample `i` for the interpolated keyframe position `u` in 0..<4.
    static func surfaceY(base: Double, x: Double, loopPosition u: Double) -> Double {
        let k = min(3, Int(u))
        let f = u - Double(k)
        let a = waveOffset(x: x, phase: phases[k])
        let b = waveOffset(x: x, phase: phases[k + 1])
        return base + a * (1 - f) + b * f
    }

    static func xs() -> [Double] { (0...waveSamples).map { Double($0) / Double(waveSamples) * 100 } }

    /// CSS/framer `easeInOut` = cubic-bezier(0.42, 0, 0.58, 1).
    static func easeInOut(_ t: Double) -> Double {
        let x1 = 0.42, y1 = 0.0, x2 = 0.58, y2 = 1.0
        func bez(_ a: Double, _ b: Double, _ s: Double) -> Double {
            3 * (1 - s) * (1 - s) * s * a + 3 * (1 - s) * s * s * b + s * s * s
        }
        var lo = 0.0, hi = 1.0
        for _ in 0..<24 {
            let mid = (lo + hi) / 2
            if bez(x1, x2, mid) < t { lo = mid } else { hi = mid }
        }
        return bez(y1, y2, (lo + hi) / 2)
    }
}

/// The glass circle: remaining (green) base, consumed (yellow) wavy liquid, burned (red) band, highlight and bubbles.
struct CalorieOrbCircle: View {
    let hasTarget: Bool
    /// consumed / target, clamped 0...1.
    let eatenTop: Double
    /// (consumed - burned) / target, clamped 0...1.
    let netTop: Double

    private static let remainingColor = Color(red: 0x4A / 255, green: 0xDE / 255, blue: 0x80 / 255)
    private static let consumedColor = Color(red: 0xFA / 255, green: 0xEA / 255, blue: 0x5C / 255)
    private static let burnedColor = Color(red: 0xF8 / 255, green: 0x71 / 255, blue: 0x71 / 255)

    var body: some View {
        TimelineView(.animation(paused: !hasTarget)) { timeline in
            Canvas { ctx, size in
                let s = size.width / 100
                let circle = CGRect(x: 3 * s, y: 3 * s, width: 94 * s, height: 94 * s)
                ctx.fill(Path(ellipseIn: circle), with: .color(.white.opacity(0.06)))
                ctx.stroke(Path(ellipseIn: circle), with: .color(.white.opacity(0.18)), lineWidth: 1.5 * s)

                if hasTarget {
                    let now = timeline.date.timeIntervalSinceReferenceDate
                    let u = (now.truncatingRemainder(dividingBy: CalorieOrbGeometry.loopDuration)) / CalorieOrbGeometry.loopDuration * 4
                    let eatenY = 100 - eatenTop * 100
                    let netY = 100 - netTop * 100
                    let xs = CalorieOrbGeometry.xs()
                    func pt(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x * s, y: y * s) }
                    let top = xs.map { pt($0, CalorieOrbGeometry.surfaceY(base: eatenY, x: $0, loopPosition: u)) }
                    let bottom = xs.map { pt($0, CalorieOrbGeometry.surfaceY(base: netY, x: $0, loopPosition: u)) }

                    var clipped = ctx
                    clipped.clip(to: Path(ellipseIn: circle))
                    clipped.fill(Path(CGRect(x: 0, y: 0, width: 100 * s, height: 100 * s)),
                                 with: .color(Self.remainingColor.opacity(0.85)))

                    var body = Path()
                    body.addLines(top)
                    body.addLine(to: pt(100, 100))
                    body.addLine(to: pt(0, 100))
                    body.closeSubpath()
                    clipped.fill(body, with: .color(Self.consumedColor.opacity(0.9)))

                    var band = Path()
                    band.addLines(top)
                    band.addLines(bottom.reversed())
                    band.closeSubpath()
                    clipped.fill(band, with: .color(Self.burnedColor.opacity(0.85)))

                    if eatenTop > 0 {
                        var line = Path()
                        line.addLines(top)
                        clipped.stroke(line, with: .color(.white.opacity(0.4)),
                                       style: StrokeStyle(lineWidth: 1 * s, lineCap: .round, lineJoin: .round))
                    }

                    if netTop > 0.08 {
                        let endY = min(100 - netTop * 100 + 3, 95)
                        for b in CalorieOrbGeometry.bubbles {
                            let t = now - b.delay
                            guard t >= 0 else { continue }
                            let p = t.truncatingRemainder(dividingBy: b.duration) / b.duration
                            let cy = 99 + (endY - 99) * CalorieOrbGeometry.easeInOut(p)
                            let half = p < 0.5 ? CalorieOrbGeometry.easeInOut(p * 2) : 1 - CalorieOrbGeometry.easeInOut((p - 0.5) * 2)
                            let opacity = 0.6 * half
                            clipped.fill(
                                Path(ellipseIn: CGRect(x: (b.x - b.r) * s, y: (cy - b.r) * s, width: 2 * b.r * s, height: 2 * b.r * s)),
                                with: .color(.white.opacity(0.4 * opacity)))
                        }
                    }
                }

                ctx.stroke(Path(ellipseIn: circle), with: .color(.white.opacity(0.3)), lineWidth: 1.5 * s)
            }
        }
        .frame(width: 144, height: 144)
    }
}

private enum GoalScreen { case summary, choice, manual, calculate }

/// Port of `CalorieOrbCard.tsx`: the three tappable figure chips (remaining -> goal flow, consumed ->
/// `onOpenCalories`, burned -> `onOpenActivity`), the trend button (`onOpenCalorieBudget`) and the liquid orb.
/// Hosts the goal flow (summary / choice / manual / calculate modals). `onGoalSaved` mirrors the web prop.
///
/// Wave animation: SwiftUI `Canvas` driven by `TimelineView`, same 2.6s five-keyframe linear loop as the SVG
/// `d` animation; bubbles reproduce the per-bubble delay/duration/easeInOut.
public struct CalorieOrbCard: View {
    public let onOpenCalories: () -> Void
    public let onOpenActivity: () -> Void
    public let onOpenCalorieBudget: () -> Void
    public let onGoalSaved: () -> Void

    @Environment(GampetooStore.self) private var store
    @State private var screen: GoalScreen?

    private static let remaining = Color(red: 0x4A / 255, green: 0xDE / 255, blue: 0x80 / 255)
    private static let consumedColor = Color(red: 0xFA / 255, green: 0xEA / 255, blue: 0x5C / 255)
    private static let burnedColor = Color(red: 0xF8 / 255, green: 0x71 / 255, blue: 0x71 / 255)

    public init(
        onOpenCalories: @escaping () -> Void, onOpenActivity: @escaping () -> Void,
        onOpenCalorieBudget: @escaping () -> Void, onGoalSaved: @escaping () -> Void = {}
    ) {
        self.onOpenCalories = onOpenCalories
        self.onOpenActivity = onOpenActivity
        self.onOpenCalorieBudget = onOpenCalorieBudget
        self.onGoalSaved = onGoalSaved
    }

    private func isOpen(_ s: GoalScreen) -> Binding<Bool> {
        Binding(get: { screen == s }, set: { if !$0 && screen == s { screen = nil } })
    }

    public var body: some View {
        _ = store.revision
        let username = store.currentUsername ?? ""
        let target = store.makeDailyLogEngine().calorieTarget(username: username)
        let consumed = store.nutritionEngine.totalCalories(username: username)
        let burned = WorkoutCalorieEngine(store: store.kvStore).getWorkoutCalories(username: username)
            + ActivityLogEngine(store: store.kvStore).getActivityCalories(username: username)
        let remaining = target.map { $0 - consumed + burned }
        let weight = WeightEngine(store: store.kvStore).getLatestWeight(username: username)
        let protein = store.makeDailyLogEngine().effectiveProteinTarget(username: username, weightKg: weight)

        let eatenTop = (target ?? 0) > 0 ? min(max(consumed / target!, 0), 1) : 0
        let netTop = (target ?? 0) > 0 ? min(max((consumed - burned) / target!, 0), 1) : 0

        return ZStack(alignment: .topTrailing) {
            HStack(spacing: 12) {
                VStack(spacing: 10) {
                    if let remaining {
                        chip(action: openGoalFlow(hasTarget: true)) {
                            VStack(alignment: .leading, spacing: 0) {
                                Text("باقیمانده کالری مجاز امروز:")
                                    .font(GampetooFont.font(size: 14, weight: .bold))
                                    .foregroundStyle(Self.remaining)
                                (Text(dashFa(remaining)).font(GampetooFont.font(size: 24, weight: .heavy))
                                    + Text(" کالری").font(GampetooFont.font(size: 14, weight: .regular)))
                                    .foregroundStyle(Self.remaining)
                            }
                        }
                        figureChip("کالری دریافتی امروز:", consumed, Self.consumedColor, onOpenCalories)
                        figureChip("کالری سوزانده شده امروز:", burned, Self.burnedColor, onOpenActivity)
                    } else {
                        chip(action: openGoalFlow(hasTarget: false)) {
                            Text("کالری هدف رو ثبت کن تا این بخش کار کنه")
                                .font(GampetooFont.font(size: 12, weight: .regular))
                                .lineSpacing(8)
                                .foregroundStyle(.white.opacity(0.5))
                                .multilineTextAlignment(.leading)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                CalorieOrbCircle(hasTarget: target != nil, eatenTop: eatenTop, netTop: netTop)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }

            if target != nil {
                Button(action: onOpenCalorieBudget) {
                    Image(systemName: "chart.line.uptrend.xyaxis") // lucide TrendingUp
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Self.remaining)
                        .frame(width: 28, height: 28)
                        .gampetooGlassChip(cornerRadius: 14)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("روند کالری مجاز هفتگی و ماهیانه")
            }
        }
        .gampetooModal(isPresented: isOpen(.summary), title: "کالری هدف") {
            CalorieGoalSummaryContent(
                calorieTarget: Int((target ?? 0).rounded()), proteinGrams: protein.map { Int($0.rounded()) },
                onOpenCalorieBudget: onOpenCalorieBudget, onChange: { screen = .choice }, onClose: { screen = nil })
        }
        .gampetooModal(isPresented: isOpen(.choice), title: "کالری هدف") {
            CalorieGoalChoiceContent(
                onManual: { screen = .manual }, onCalculate: { screen = .calculate }, onClose: { screen = nil })
        }
        .gampetooModal(isPresented: isOpen(.manual), title: "کالری هدف روزانه") {
            TargetCaloriesContent(onSaved: goalSaved, onClose: { screen = nil })
        }
        .gampetooModal(isPresented: isOpen(.calculate), title: "محاسبه کالری هدف") {
            CalorieGoalContent(onSaved: goalSaved, onClose: { screen = nil })
        }
    }

    private func goalSaved() {
        screen = nil
        onGoalSaved()
    }

    private func openGoalFlow(hasTarget: Bool) -> () -> Void {
        { screen = hasTarget ? .summary : .choice }
    }

    private func chip<C: View>(action: @escaping () -> Void, @ViewBuilder content: () -> C) -> some View {
        Button(action: action) {
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .gampetooGlassChip(cornerRadius: 16)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain) // glass-static
    }

    private func figureChip(_ title: String, _ value: Double, _ color: Color, _ action: @escaping () -> Void) -> some View {
        chip(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(GampetooFont.font(size: 12, weight: .bold))
                (Text(dashFa(value)).font(GampetooFont.font(size: 16, weight: .bold))
                    + Text(" کالری").font(GampetooFont.font(size: 12, weight: .regular)))
            }
            .foregroundStyle(color)
        }
    }
}
