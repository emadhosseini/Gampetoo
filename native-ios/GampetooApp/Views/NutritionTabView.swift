import SwiftUI
import GampetooCore

private enum NutritionSubTab: Hashable {
    case meal
    case nutrition
}

/// Native counterpart of `DailyLogPage.tsx` (iOS branch): pill tab bar ("وعده غذایی" / "برنامه غذایی") over
/// swipeable pages inside one vertical scroll view (same composition as `TrainingTabView`).
///
/// - `onEditPlan`: web `/settings/nutrition/<type>` (pencil on the plan header).
/// - `onOpenNutritionSettings`: web `/settings/nutrition`.
/// - `onImportText`: opens the plan detail page with the text-import modal.
///
/// Modals declared inside the panels are hoisted to this root by `.gampetooModalHost()`.
public struct NutritionTabView: View {
    @Environment(GampetooStore.self) private var store

    private let onEditPlan: (MealPlanType) -> Void
    private let onOpenNutritionSettings: () -> Void
    private let onImportText: (MealPlanType) -> Void

    @State private var subTab: NutritionSubTab = .meal

    public init(
        onEditPlan: @escaping (MealPlanType) -> Void = { _ in },
        onOpenNutritionSettings: @escaping () -> Void = {},
        onImportText: @escaping (MealPlanType) -> Void = { _ in }
    ) {
        self.onEditPlan = onEditPlan
        self.onOpenNutritionSettings = onOpenNutritionSettings
        self.onImportText = onImportText
    }

    private static let tabs: [GampetooPillTabItem<NutritionSubTab>] = [
        GampetooPillTabItem(id: .meal, title: "وعده غذایی", systemImage: "fork.knife"),
        GampetooPillTabItem(id: .nutrition, title: "برنامه غذایی", systemImage: "book"),
    ]

    public var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 0) {
                GampetooPillTabBar(items: Self.tabs, selection: $subTab)

                GampetooSwipeablePages(ids: [NutritionSubTab.meal, .nutrition], selection: $subTab) { id in
                    switch id {
                    case .meal:
                        DailyLogTabContent(scrollable: false)
                    case .nutrition:
                        MealPlanTabContent(
                            scrollable: false,
                            onEditPlan: onEditPlan,
                            onOpenNutritionSettings: onOpenNutritionSettings,
                            onImportText: onImportText)
                    }
                }
            }
            .padding(.bottom, 144) // pb-36
        }
        .refreshable { await store.syncNow() }
        .gampetooModalHost()
        .onAppear { GampetooWidgetSnapshot.push(store: store) }
    }
}
