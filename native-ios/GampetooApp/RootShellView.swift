import SwiftUI
import WidgetKit
import GampetooCore

public enum MainTab: String, Hashable {
    case home
    case training
    case nutrition
    case progress
}

/// Top-level native iOS shell mirroring `Layout.tsx` + `SideMenu.tsx` + `BottomNavigation.tsx`:
/// - Edge-to-edge Forest Mesh Background (via `.background` so layout stays locked to safe areas)
/// - Interactive right-edge swipeable Liquid Glass SideMenu
/// - 4 Native iOS tabs (خانه / تمرین / تغذیه / پیشرفت)
/// - iOS 26/27 Two-Piece Floating Liquid Glass Dock + detached (+) orb + Quick-Add Popover
public struct RootShellView: View {
    @Environment(GampetooStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase

    @State private var activeTab: MainTab = .home
    /// Sub-pages (progress details, profile) stacked over the active tab.
    @State private var router = GampetooRouter()
    @State private var quickAddOpen = false
    @State private var menuOpen = false
    @State private var settingsOpen = false
    @State private var setupPending = false
    @State private var quickFoodOpen = false
    @State private var weightOpen = false
    @State private var waterOpen = false
    @State private var activityOpen = false

    private let mainTabs: [LiquidTabItem<MainTab>] = [
        LiquidTabItem(id: .home, title: "خانه", systemImage: "house.fill"),
        LiquidTabItem(id: .training, title: "تمرین", systemImage: "dumbbell.fill"),
        LiquidTabItem(id: .nutrition, title: "تغذیه", systemImage: "fork.knife"),
        LiquidTabItem(id: .progress, title: "پیشرفت", systemImage: "chart.line.uptrend.xyaxis"),
    ]

    public var body: some View {
        Group {
            // `setupPending` keeps the setup page mounted after `currentUsername` is set, until the post-login
            // sync has finished and it calls `onAuthenticated`.
            if !store.isSignedIn || setupPending {
                SetupProgramPageView(onAuthenticated: { setupPending = false })
                    .onAppear {
                        setupPending = true
                        resetNavigation()
                    }
            } else {
                signedInRoot
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(GampetooMeshBackground())
        .preferredColorScheme(.dark)
        .environment(\.layoutDirection, .rightToLeft)
        .task {
            let notifications = GampetooNotifications.shared
            notifications.applySavedPrefs(store: store)
            notifications.clearDelivered()
            syncHealthIfEnabled()
            let prefs = notifications.prefs(store: store)
            _ = await notifications.syncDailyReminders(prefs)
            if prefs.pushEnabled { _ = await notifications.registerForPush() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                GampetooNotifications.shared.clearDelivered()
                syncHealthIfEnabled()
                Task {
                    await GampetooNotifications.shared.syncPushToken(store: store)
                }
                Task {
                    await store.syncNow()
                    pushWidgetSnapshot()
                }
            } else if phase == .background {
                pushWidgetSnapshot()
            }
        }
        .onChange(of: store.revision) { _, _ in
            pushWidgetSnapshot()
            GampetooWatchContext.push(store: store)
        }
        .onChange(of: store.isSignedIn) { _, signedIn in
            if signedIn { GampetooExternalActions.shared.drain() }
        }
    }

    private var signedInRoot: some View {
        GampetooSideMenuContainer(
            isOpen: $menuOpen,
            onNavigate: { route in
                quickAddOpen = false
                switch route {
                case .workoutLibrary: router.push(.workoutLibrary(nil))
                case .programBuilder: router.push(.programBuilder)
                case .nutritionPlans: router.push(.nutritionPlans)
                case .profile: router.push(.profile)
                }
            },
            onOpenSettings: {
                menuOpen = false
                settingsOpen = true
            },
            showsMenuButton: router.current == nil && activeTab == .home,
            currentRoute: router.current?.menuRoute
        ) {
            // One host around pages + dock, so page modals render above the dock.
            signedInShell
                .gampetooModalHost()
        }
        .quickAddMealFlow(trigger: $quickFoodOpen)
        .overlay { WeightLogSheet(isPresented: $weightOpen, onSaved: { router.push(.weight) }) }
        .overlay {
            WaterLogSheet(isPresented: $waterOpen, onLogged: {
                router.popToRoot()
                activeTab = .progress
            })
        }
        .overlay { ActivityLogSheet(isPresented: $activityOpen, onLogged: { router.push(.activity) }) }
        .gampetooModal(isPresented: $settingsOpen) {
            GampetooSettingsPopup(onReset: resetNavigation) { settingsOpen = false }
        }
        .whatsNewNotifier()
    }

    private func resetNavigation() {
        router.popToRoot()
        activeTab = .home
        menuOpen = false
        settingsOpen = false
        quickAddOpen = false
    }

    private func syncHealthIfEnabled() {
        guard GampetooHealthManager.shared.isHealthKitEnabled(store: store) else { return }
        Task { _ = await GampetooHealthManager.shared.syncFromAppleHealth(store: store) }
    }

    private var signedInShell: some View {
        ZStack(alignment: .bottom) {
            Group {
                if let route = router.current {
                    GampetooRouteView(route: route, router: router, onGoHome: {
                        router.popToRoot()
                        activeTab = .home
                    })
                } else {
                switch activeTab {
                case .home:
                    HomeView(onOpenProgram: { router.push(.programBuilder) })
                case .training:
                    TrainingTabView(onOpenWorkoutLibrary: { type in
                        router.push(.workoutLibrary(type))
                    })
                case .nutrition:
                    NutritionTabView(
                        onEditPlan: { router.push(.nutritionPlan($0, startWithImport: false)) },
                        onOpenNutritionSettings: { router.push(.nutritionPlans) },
                        onImportText: { router.push(.nutritionPlan($0, startWithImport: true)) })
                case .progress:
                    ProgressTabView(router: router)
                }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .blur(radius: quickAddOpen ? 8 : 0)
            .animation(.easeOut(duration: 0.2), value: quickAddOpen)

            if quickAddOpen {
                Color.black.opacity(0.25)
                    .ignoresSafeArea()
                    .onTapGesture {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.80)) {
                            quickAddOpen = false
                        }
                    }
            }

            VStack(spacing: 12) {
                if quickAddOpen {
                    IosQuickAddPopover(actions: [
                        .init(title: "افزودن غذا", emoji: "🍽️", action: {
                            closeQuickAdd(); quickFoodOpen = true
                        }),
                        .init(title: "ثبت وزن", emoji: "", customIcon: AnyView(QuickAddScaleIcon()), action: {
                            closeQuickAdd(); weightOpen = true
                        }),
                        .init(title: "ثبت آب", emoji: "💧", action: {
                            closeQuickAdd(); waterOpen = true
                        }),
                        .init(title: "ثبت فعالیت", emoji: "🔥", action: {
                            closeQuickAdd(); activityOpen = true
                        }),
                    ])
                    .transition(.scale(scale: 0.88, anchor: .bottomLeading).combined(with: .opacity))
                }

                HStack(spacing: 10) {
                    IosLiquidBubbleBar(
                        items: mainTabs,
                        selection: Binding(
                            get: { router.current?.tab ?? activeTab },
                            set: { next in
                                quickAddOpen = false
                                router.popToRoot()
                                activeTab = next
                            }
                        ),
                        height: 62,
                        onReselect: { _ in
                            quickAddOpen = false
                            router.popToRoot()
                        }
                    )

                    IosLiquidGlassOrbButton(isOpen: quickAddOpen) {
                        withAnimation(.spring(response: 0.30, dampingFraction: 0.78)) {
                            quickAddOpen.toggle()
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
    }

    private func closeQuickAdd() {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.80)) { quickAddOpen = false }
    }

    private func pushWidgetSnapshot() {
        GampetooWidgetSnapshot.push(store: store)
    }
}
