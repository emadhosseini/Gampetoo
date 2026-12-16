import SwiftUI
import GampetooCore

/// Port of `ProgressPage.tsx`: today's dashboard card, the strength radar card and the body-shape card.
public struct ProgressTabView: View {
    @Environment(GampetooStore.self) private var store
    private let router: GampetooRouter

    public init(router: GampetooRouter) {
        self.router = router
    }

    public var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            ProgressDashboardContent(
                onOpenWeight: { router.push(.weight) },
                onOpenCalories: { router.push(.calories) },
                onOpenActivity: { router.push(.activity) },
                onOpenCalorieBudget: { router.push(.calorieBudget) }
            ) {
                StrengthSectionContent(onOpenBodyMeasurements: { router.push(.bodyMeasurements) })
            }
            .padding(.bottom, 144) // pb-36
        }
        .refreshable { await store.syncNow() }
        .gampetooModalHost()
    }
}
