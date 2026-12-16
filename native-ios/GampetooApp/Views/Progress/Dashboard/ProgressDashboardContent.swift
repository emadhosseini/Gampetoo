import SwiftUI
import GampetooCore

/// Port of `TodayDashboardCard.tsx`: `glass-panel glass-static w-full rounded-2xl p-4` with the heading
/// "داشبورد امروز" and weight / calorie orb / protein / water sections split by white/10 dividers.
public struct TodayDashboardCard: View {
    public let onOpenWeight: () -> Void
    public let onOpenCalories: () -> Void
    public let onOpenActivity: () -> Void
    public let onOpenCalorieBudget: () -> Void

    // Bumped when the calorie-goal flow saves (web `version`): remounts the weight/protein rows.
    @State private var version = 0

    public init(
        onOpenWeight: @escaping () -> Void, onOpenCalories: @escaping () -> Void,
        onOpenActivity: @escaping () -> Void, onOpenCalorieBudget: @escaping () -> Void
    ) {
        self.onOpenWeight = onOpenWeight
        self.onOpenCalories = onOpenCalories
        self.onOpenActivity = onOpenActivity
        self.onOpenCalorieBudget = onOpenCalorieBudget
    }

    public var body: some View {
        VStack(spacing: 8) {
            Text("داشبورد امروز")
                .font(GampetooFont.font(size: 14, weight: .bold))
                .foregroundStyle(.white.opacity(0.7))
                .frame(maxWidth: .infinity)

            VStack(spacing: 12) {
                WeightProgressRow(onOpenWeight: onOpenWeight).id(version)

                section(minHeight: 160) {
                    CalorieOrbCard(
                        onOpenCalories: onOpenCalories, onOpenActivity: onOpenActivity,
                        onOpenCalorieBudget: onOpenCalorieBudget, onGoalSaved: { version += 1 })
                }
                section { ProteinProgressRow().id(version) }
                section { WaterProgressRow() }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .gampetooGlassPanel(cornerRadius: 16)
    }

    /// `border-t border-white/10 pt-3` (+ optional `min-h-40` = 160pt including the border and padding).
    private func section<C: View>(minHeight: CGFloat? = nil, @ViewBuilder content: () -> C) -> some View {
        VStack(spacing: 0) {
            DashDivider()
            content()
                .padding(.top, 12)
                .frame(maxHeight: .infinity, alignment: .center)
        }
        .frame(minHeight: minHeight)
    }
}

/// The dashboard portion of `ProgressPage.tsx` (`space-y-4 px-5 pb-5 pt-10`): `TodayDashboardCard`, followed by
/// the `strengthAndBodyShapeSlot` where the strength radar card and the body-silhouette button are placed
/// (owned elsewhere).
public struct ProgressDashboardContent<StrengthAndBodyShapeSlot: View>: View {
    public let onOpenWeight: () -> Void
    public let onOpenCalories: () -> Void
    public let onOpenActivity: () -> Void
    public let onOpenCalorieBudget: () -> Void
    private let strengthAndBodyShapeSlot: StrengthAndBodyShapeSlot

    public init(
        onOpenWeight: @escaping () -> Void, onOpenCalories: @escaping () -> Void,
        onOpenActivity: @escaping () -> Void, onOpenCalorieBudget: @escaping () -> Void,
        @ViewBuilder strengthAndBodyShapeSlot: () -> StrengthAndBodyShapeSlot
    ) {
        self.onOpenWeight = onOpenWeight
        self.onOpenCalories = onOpenCalories
        self.onOpenActivity = onOpenActivity
        self.onOpenCalorieBudget = onOpenCalorieBudget
        self.strengthAndBodyShapeSlot = strengthAndBodyShapeSlot()
    }

    public var body: some View {
        VStack(spacing: 16) {
            TodayDashboardCard(
                onOpenWeight: onOpenWeight, onOpenCalories: onOpenCalories,
                onOpenActivity: onOpenActivity, onOpenCalorieBudget: onOpenCalorieBudget)

            // --- slot: strength radar card + body silhouette button (another owner) ---
            strengthAndBodyShapeSlot
        }
        .padding(.horizontal, 20)
        .padding(.top, 40)
        .padding(.bottom, 20)
    }
}

public extension ProgressDashboardContent where StrengthAndBodyShapeSlot == EmptyView {
    init(
        onOpenWeight: @escaping () -> Void, onOpenCalories: @escaping () -> Void,
        onOpenActivity: @escaping () -> Void, onOpenCalorieBudget: @escaping () -> Void
    ) {
        self.init(
            onOpenWeight: onOpenWeight, onOpenCalories: onOpenCalories,
            onOpenActivity: onOpenActivity, onOpenCalorieBudget: onOpenCalorieBudget,
            strengthAndBodyShapeSlot: { EmptyView() })
    }
}
