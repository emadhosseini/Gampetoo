import SwiftUI
import GampetooCore

/// Sub-pages that render inside the shell (dock stays visible), mirroring the nested routes of `App.tsx`.
public enum GampetooRoute: Hashable {
    case weight                           // /progress/weight
    case calories                         // /progress/calories
    case activity                         // /progress/activity
    case calorieBudget                    // /progress/calorie-budget
    case bodyMeasurements                 // /progress/body-measurements
    case bodyMeasurement(MeasurementType) // /progress/body-measurements/:type
    case profile                          // /profile
    case programBuilder                   // /settings/program
    case workoutLibrary(String?)          // /settings/workouts, or /settings/workouts/:id when non-nil
    case nutritionPlans                   // /settings/nutrition
    case nutritionPlan(MealPlanType, startWithImport: Bool) // /settings/nutrition/:type

    /// Dock item highlighted for this route; nil keeps the underlying tab highlighted.
    var tab: MainTab? {
        switch self {
        case .weight, .calories, .activity, .calorieBudget, .bodyMeasurements, .bodyMeasurement:
            return .progress
        case .profile, .programBuilder, .workoutLibrary, .nutritionPlans, .nutritionPlan:
            return nil
        }
    }

    /// Side-menu row highlighted while this route is shown (web: `pathname.startsWith(to)`).
    var menuRoute: SideMenuRoute? {
        switch self {
        case .profile: return .profile
        case .programBuilder: return .programBuilder
        case .workoutLibrary: return .workoutLibrary
        case .nutritionPlans, .nutritionPlan: return .nutritionPlans
        default: return nil
        }
    }
}

/// History stack of sub-pages over the active tab. `push` = web `navigate(path)`, `pop` = web `navigate(-1)`.
/// Owned by `RootShellView`.
@MainActor
@Observable
public final class GampetooRouter {
    public private(set) var stack: [GampetooRoute] = []

    public init() {}

    public var current: GampetooRoute? { stack.last }

    public func push(_ route: GampetooRoute) {
        guard stack.last != route else { return }
        stack.append(route)
    }

    public func pop() {
        if !stack.isEmpty { stack.removeLast() }
    }

    public func popToRoot() {
        stack.removeAll()
    }
}

/// Renders one `GampetooRoute`. Stat chart pages own their scroll view and dock inset; plain-content pages get
/// both here. Modals hoist to the shell's `.gampetooModalHost()` (above the dock).
struct GampetooRouteView: View {
    @Environment(GampetooStore.self) private var store
    let route: GampetooRoute
    let router: GampetooRouter
    /// Web `navigate("/")` after the program builder saves.
    let onGoHome: () -> Void

    var body: some View {
        Group {
            if case .workoutLibrary = route {
                // The flow has its own back stack and attaches the swipe-back gesture itself.
                page
            } else {
                page.gampetooSwipeBack(onBack: { router.pop() })
            }
        }
        .id(route)
    }

    @ViewBuilder
    private var page: some View {
        let back = { router.pop() }
        switch route {
        case .weight:
            WeightDetailView(onBack: back)
        case .calories:
            CaloriesDetailView(onBack: back)
        case .activity:
            ActivityDetailView(onBack: back)
        case .calorieBudget:
            CalorieBudgetDetailView(onBack: back)
        case .bodyMeasurement(let type):
            BodyMeasurementDetailView(type: type, onBack: back)
        case .bodyMeasurements:
            scrolling {
                BodyMeasurementsView(onBack: back, onOpenType: { router.push(.bodyMeasurement($0)) })
            }
        case .profile:
            scrolling { ProfileView(onBack: back) }
        case .programBuilder:
            docked { ProgramBuilderPageView(onBack: back, onSaved: onGoHome) }
        case .workoutLibrary(let workoutId):
            docked { WorkoutLibraryFlowView(selectedWorkoutId: workoutId, onExit: back) }
        case .nutritionPlans:
            docked {
                NutritionPlanLibraryView(
                    onBack: back,
                    onOpenPlan: { router.push(.nutritionPlan($0, startWithImport: false)) })
            }
        case .nutritionPlan(let type, let startWithImport):
            docked { NutritionPlanDetailView(type: type, startWithImport: startWithImport, onBack: back) }
        }
    }

    /// For pages that own their ScrollView: adds the rest of Layout's `main` pb-36 (they already pad 20).
    private func docked<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .safeAreaPadding(.bottom, 124)
    }

    private func scrolling<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            content()
                .padding(.bottom, 144) // Layout `main` pb-36 (floating dock)
        }
        .refreshable { await store.syncNow() }
        .gampetooModalHost()
    }
}
