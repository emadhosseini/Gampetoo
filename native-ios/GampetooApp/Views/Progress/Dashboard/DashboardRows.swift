import SwiftUI
import GampetooCore

private func hexColor(_ hex: UInt32, opacity: Double = 1) -> Color {
    Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
          blue: Double(hex & 0xFF) / 255, opacity: opacity)
}

// MARK: - Weight

/// `WeightBmiGauge`: the 200x112 semicircle dial (every zone coloured, active zone 100% / others 55%) with a
/// pivoted needle, max width 160pt, weight text below. Without a height it shows the "add your height" note.
struct DashWeightBmiGauge: View {
    let weight: Double
    let height: Double?

    var body: some View {
        if let height {
            let bmi = BmiGauge.bmi(weightKg: weight, heightCm: height)
            let active = BmiGauge.zone(for: bmi)
            VStack(spacing: 4) {
                Canvas { ctx, size in
                    let s = size.width / 200
                    for zone in BmiGauge.zones {
                        let from = BmiGauge.angle(for: zone.from) - BmiGauge.segmentGapDeg
                        let to = BmiGauge.angle(for: zone.to) + BmiGauge.segmentGapDeg
                        var path = Path()
                        let steps = 48
                        for i in 0...steps {
                            let a = from + (to - from) * Double(i) / Double(steps)
                            let p = BmiGauge.polar(angleDeg: a)
                            let pt = CGPoint(x: p.x * s, y: p.y * s)
                            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
                        }
                        ctx.stroke(
                            path, with: .color(hexColor(zone.hex, opacity: zone == active ? 1 : 0.55)),
                            style: StrokeStyle(lineWidth: BmiGauge.stroke * s, lineCap: .round, lineJoin: .round))
                    }
                    // Needle: rotate(90 - angle) about (100,100) of a vertical 72-unit arm.
                    let rho = (90 - BmiGauge.angle(for: bmi)) * .pi / 180
                    var needle = Path()
                    needle.move(to: CGPoint(x: 100 * s, y: 100 * s))
                    needle.addLine(to: CGPoint(x: (100 + 72 * sin(rho)) * s, y: (100 - 72 * cos(rho)) * s))
                    ctx.stroke(needle, with: .color(.white), style: StrokeStyle(lineWidth: 3 * s, lineCap: .round))
                    ctx.fill(Path(ellipseIn: CGRect(x: 93 * s, y: 93 * s, width: 14 * s, height: 14 * s)), with: .color(.white))
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: 96.5 * s, y: 96.5 * s, width: 7 * s, height: 7 * s)),
                        with: .color(Color(red: 0x18 / 255, green: 0x18 / 255, blue: 0x1B / 255)))
                }
                .aspectRatio(200.0 / 112.0, contentMode: .fit)

                weightText
            }
            .frame(maxWidth: 160)
            .frame(maxWidth: .infinity)
        } else {
            VStack(spacing: 8) {
                weightText
                Text("برای نمایش گیج وضعیت وزن، قدت رو هم توی پروفایل ثبت کن")
                    .font(GampetooFont.font(size: 12, weight: .regular))
                    .lineSpacing(8)
                    .foregroundStyle(.white.opacity(0.5))
                    .multilineTextAlignment(.center)
            }
            .padding(.vertical, 24)
            .frame(maxWidth: 160)
            .frame(maxWidth: .infinity)
        }
    }

    private var weightText: some View {
        (Text(dashFa(weight)).font(GampetooFont.font(size: 18, weight: .bold)).foregroundStyle(.white)
            + Text(" کیلوگرم").font(GampetooFont.font(size: 12, weight: .regular)).foregroundStyle(.white.opacity(0.6)))
            .multilineTextAlignment(.center)
    }
}

/// Port of `WeightProgressRow.tsx`: header ("وزن" + BMI zone label), BMI gauge, current/target line with the
/// target pencil. Tapping anywhere but the pencil calls `onOpenWeight` (web `navigate("/progress/weight")`).
/// The pencil opens `TargetWeightContent` in a `.gampetooModal` titled "وزن هدف".
public struct WeightProgressRow: View {
    public let onOpenWeight: () -> Void

    @Environment(GampetooStore.self) private var store
    @State private var targetOpen = false

    public init(onOpenWeight: @escaping () -> Void) { self.onOpenWeight = onOpenWeight }

    public var body: some View {
        _ = store.revision
        let username = store.currentUsername ?? ""
        let engine = WeightEngine(store: store.kvStore)
        let current = engine.getWeightLog(username: username).last?.weight
        let height = UserBodyProfile.read(store: store.kvStore, username: username).heightCm
        let target = engine.getTargetWeight(username: username)
        let remaining = (current != nil && target != nil) ? (abs(current! - target!) * 10).rounded() / 10 : nil
        let bmi = (current != nil && height != nil) ? BmiGauge.bmi(weightKg: current!, heightCm: height!) : nil
        let zone = bmi.map(BmiGauge.zone(for:))

        return VStack(spacing: 8) {
            HStack {
                HStack(spacing: 8) {
                    Image(systemName: "scalemass") // lucide Weight
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(.white.opacity(0.7))
                        .frame(width: 18, height: 18)
                    Text("وزن")
                        .font(GampetooFont.font(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                }
                Spacer(minLength: 0)
                if let zone {
                    Text(zone.label)
                        .font(GampetooFont.font(size: 12, weight: .bold))
                        .foregroundStyle(hexColor(zone.hex))
                }
            }

            if let current {
                DashWeightBmiGauge(weight: current, height: height)

                HStack {
                    Text("وزن فعلی: \(dashFa(current)) کیلوگرم")
                    Spacer(minLength: 8)
                    HStack(spacing: 8) {
                        Text(target.map {
                            "هدف: \(dashFa($0)) کیلوگرم" + (remaining.map { " (\(dashFa($0)) مانده)" } ?? "")
                        } ?? "بدون هدف")
                        DashPencilChip(accessibilityLabel: "تغییر وزن هدف") { targetOpen = true }
                    }
                }
                .font(GampetooFont.font(size: 12, weight: .regular))
                .foregroundStyle(.white.opacity(0.5))
            } else {
                Text("برای این بخش، اول وزنت رو ثبت کن")
                    .font(GampetooFont.font(size: 12, weight: .regular))
                    .lineSpacing(8)
                    .foregroundStyle(.white.opacity(0.5))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { onOpenWeight() }
        .gampetooModal(isPresented: $targetOpen, title: "وزن هدف") {
            TargetWeightContent(onSaved: {}, onClose: { targetOpen = false })
        }
    }
}

// MARK: - Water

/// Port of `WaterProgressRow.tsx`: tapping the row opens the water log sheet, the pencil opens
/// `WaterGoalContent` (modal title "هدف روزانه آب"). Pushes widget + watch context after changes.
public struct WaterProgressRow: View {
    @Environment(GampetooStore.self) private var store
    @State private var addOpen = false
    @State private var goalOpen = false

    private static let barColor = Color(red: 0x38 / 255, green: 0xBD / 255, blue: 0xF8 / 255)

    public init() {}

    public var body: some View {
        _ = store.revision
        let glasses = store.todaysWaterGlasses
        let goal = store.waterGoal
        let fraction = min(1, goal > 0 ? Double(glasses) / Double(goal) : 0)
        let remaining = max(0, goal - glasses)

        return VStack(spacing: 8) {
            HStack {
                HStack(spacing: 8) {
                    Image(systemName: "drop") // lucide Droplet
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(.white.opacity(0.7))
                        .frame(width: 18, height: 18)
                    Text("آب")
                        .font(GampetooFont.font(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                }
                Spacer(minLength: 0)
                Text("\(dashFa(remaining)) لیوان مانده")
                    .font(GampetooFont.font(size: 14, weight: .bold))
                    .foregroundStyle(Self.barColor)
            }

            DashProgressBar(fraction: fraction, color: Self.barColor)

            HStack {
                Text("دریافت شده: \(dashFa(glasses)) لیوان")
                Spacer(minLength: 8)
                HStack(spacing: 8) {
                    Text("هدف: \(dashFa(goal)) لیوان")
                    DashPencilChip(accessibilityLabel: "تغییر هدف روزانه آب") { goalOpen = true }
                }
            }
            .font(GampetooFont.font(size: 12, weight: .regular))
            .foregroundStyle(.white.opacity(0.5))
        }
        .contentShape(Rectangle())
        .onTapGesture { addOpen = true }
        .overlay {
            WaterLogSheet(isPresented: $addOpen, onLogged: pushExternal)
        }
        .gampetooModal(isPresented: $goalOpen, title: "هدف روزانه آب") {
            WaterGoalContent(onSaved: {
                goalOpen = false
                pushExternal()
            }, onClose: { goalOpen = false })
        }
    }

    private func pushExternal() {
        GampetooWidgetSnapshot.push(store: store)
        GampetooWatchContext.push(store: store)
    }
}

// MARK: - Protein

/// Port of `ProteinProgressRow.tsx`: remaining grams coloured by standing, red bar, consumed / allowed line.
public struct ProteinProgressRow: View {
    @Environment(GampetooStore.self) private var store

    private static let barColor = Color(red: 0xEF / 255, green: 0x44 / 255, blue: 0x44 / 255)

    public init() {}

    public var body: some View {
        _ = store.revision
        let username = store.currentUsername ?? ""
        let weight = WeightEngine(store: store.kvStore).getLatestWeight(username: username)
        let consumed = store.nutritionEngine.totalProtein(username: username)
        let target = store.makeDailyLogEngine().effectiveProteinTarget(username: username, weightKg: weight)

        return Group {
            if let target {
                let standing = MacroStanding.standing(grams: consumed, target: target, hasUpperLimit: false)
                let remaining = max(0, target - consumed)
                let fraction = min(1, target > 0 ? consumed / target : 0)
                VStack(spacing: 8) {
                    HStack {
                        HStack(spacing: 8) {
                            Image(systemName: "fork.knife") // lucide Beef
                                .font(.system(size: 15, weight: .regular))
                                .foregroundStyle(.white.opacity(0.7))
                                .frame(width: 18, height: 18)
                            Text("پروتئین")
                                .font(GampetooFont.font(size: 14, weight: .bold))
                                .foregroundStyle(.white)
                        }
                        Spacer(minLength: 0)
                        Text("\(dashFa(remaining)) گرم مانده")
                            .font(GampetooFont.font(size: 14, weight: .bold))
                            .foregroundStyle(standing.color)
                    }
                    DashProgressBar(fraction: fraction, color: Self.barColor)
                    HStack {
                        Text("دریافت شده: \(dashFa(consumed)) گرم")
                        Spacer(minLength: 8)
                        Text("مجاز: \(dashFa(target)) گرم")
                    }
                    .font(GampetooFont.font(size: 12, weight: .regular))
                    .foregroundStyle(.white.opacity(0.5))
                }
            } else {
                VStack(spacing: 4) {
                    Image(systemName: "fork.knife")
                        .font(.system(size: 18))
                        .foregroundStyle(.white.opacity(0.4))
                    Text("برای هدف پروتئین، اول وزنت رو ثبت کن")
                        .font(GampetooFont.font(size: 12, weight: .regular))
                        .lineSpacing(8)
                        .foregroundStyle(.white.opacity(0.5))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}
