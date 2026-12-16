import SwiftUI
import GampetooCore

/// The strength part of `ProgressPage.tsx`, below `TodayDashboardCard` (the page's `space-y-4`, so 16pt between cards):
///
///  1. glass-panel rounded-2xl p-4: centred title "شاخص قدرت کلی بدن" (text-sm semibold white/70), mt-2, then
///     `OverallStrengthRadarView` (score, level badge/progress, radar, insight).
///  2. tappable glass-panel "شکل بدن" card: live `BodySilhouetteView` (h-44, max-w-64, yellow radial glow behind),
///     divider row "اندازه‌های بدن" / "ثبت و روند دور بازو، سینه، کمر و..." with a trailing `chevron.left`
///     (lucide ChevronLeft). Tapping calls `onOpenBodyMeasurements` (web: navigate("/progress/body-measurements")).
///
/// No horizontal/page padding is applied (web page padding `px-5 pb-5 pt-10` belongs to the enclosing page).
///
/// - `init(onOpenBodyMeasurements:)`: reads everything from the `GampetooStore` environment (workout library,
///   `emad-exercise-set-log`, `emad-body-measurements`) and re-evaluates on `store.revision`.
/// - `init(strength:shapeValues:onOpenBodyMeasurements:)`: explicit data (previews/tests).
public struct StrengthSectionContent: View {
    @Environment(GampetooStore.self) private var store

    private let onOpenBodyMeasurements: () -> Void
    private let overrideStrength: StrengthDashboardData?
    private let overrideShape: BodyShapeValues?

    public init(onOpenBodyMeasurements: @escaping () -> Void) {
        self.onOpenBodyMeasurements = onOpenBodyMeasurements
        self.overrideStrength = nil
        self.overrideShape = nil
    }

    public init(strength: StrengthDashboardData, shapeValues: BodyShapeValues, onOpenBodyMeasurements: @escaping () -> Void) {
        self.onOpenBodyMeasurements = onOpenBodyMeasurements
        self.overrideStrength = strength
        self.overrideShape = shapeValues
    }

    private var strength: StrengthDashboardData {
        if let overrideStrength { return overrideStrength }
        _ = store.revision
        let username = store.currentUsername ?? ""
        return StrengthStatsEngine.getStrengthDashboardData(
            library: store.workoutEngine.getLibrary(username: username),
            setLog: ExerciseSetLogEngine(store: store.kvStore),
            username: username)
    }

    private var shapeValues: BodyShapeValues {
        if let overrideShape { return overrideShape }
        _ = store.revision
        return BodyShapeEngine.getBodyShapeValues(store: store.kvStore, username: store.currentUsername ?? "")
    }

    public var body: some View {
        VStack(spacing: 16) {
            strengthPanel
            bodyShapeCard
        }
        .environment(\.layoutDirection, .rightToLeft)
    }

    private var strengthPanel: some View {
        VStack(spacing: 0) {
            Text("شاخص قدرت کلی بدن")
                .font(GampetooFont.font(size: 14, weight: .semibold))
                .foregroundColor(.white.opacity(0.7))
                .frame(maxWidth: .infinity)
            OverallStrengthRadarView(data: strength)
                .padding(.top, 8)   // mt-2
        }
        .padding(16)
        .gampetooGlassPanel(cornerRadius: 16)
    }

    private var bodyShapeCard: some View {
        Button(action: onOpenBodyMeasurements) {
            VStack(spacing: 4) {   // gap-1
                Text("شکل بدن")
                    .font(GampetooFont.font(size: 14, weight: .semibold))
                    .foregroundColor(.white.opacity(0.7))

                ZStack {
                    // radial-gradient(closest-side, rgb(250 234 92 / 16%), transparent 70%), blur-2xl
                    GeometryReader { geo in
                        Circle()
                            .fill(RadialGradient(
                                stops: [
                                    .init(color: Color(red: 250 / 255, green: 234 / 255, blue: 92 / 255).opacity(0.16), location: 0),
                                    .init(color: .clear, location: 0.7),
                                ],
                                center: .center, startRadius: 0, endRadius: 50))
                            .frame(width: 100, height: 100)
                            .scaleEffect(x: geo.size.width / 100, y: geo.size.height / 100)
                            .frame(width: geo.size.width, height: geo.size.height)
                            .blur(radius: 40)
                    }
                    BodySilhouetteView(values: shapeValues)
                }
                .frame(maxWidth: 256)       // max-w-64
                .frame(height: 176)         // h-44

                VStack(spacing: 0) {
                    Rectangle().fill(Color.white.opacity(0.10)).frame(height: 0.5)   // border-t white/10
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("اندازه‌های بدن")
                                .font(GampetooFont.font(size: 14, weight: .semibold))
                                .foregroundColor(.white)
                            Text("ثبت و روند دور بازو، سینه، کمر و...")
                                .font(GampetooFont.font(size: 12))
                                .foregroundColor(.white.opacity(0.5))
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.left")   // lucide ChevronLeft, 18pt
                            .font(.system(size: 18))
                            .foregroundColor(.white.opacity(0.5))
                    }
                    .padding(.top, 12)      // pt-3
                }
                .frame(maxWidth: .infinity)
            }
            .frame(maxWidth: .infinity)
            .padding(16)
            .gampetooGlassPanel(cornerRadius: 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(GampetooPressScaleStyle())
    }
}
