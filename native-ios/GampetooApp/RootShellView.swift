import SwiftUI
import WidgetKit
import GampetooCore

public enum MainTab: String, Hashable {
    case home
    case training
    case nutrition
    case progress
}

/// Top-level native iOS shell mirroring `Layout.tsx` + `BottomNavigation.tsx`:
/// - Forest Mesh Background
/// - 4 Native iOS tabs (خانه / تمرین / تغذیه / پیشرفت)
/// - iOS 26/27 Two-Piece Floating Liquid Glass Dock + detached (+) orb
/// - Floating Quick-Add Popover with content blur
public struct RootShellView: View {
    @Environment(GampetooStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase

    @State private var activeTab: MainTab = .home
    @State private var quickAddOpen = false
    @State private var menuOpen = false
    @State private var quickMealSlot: MealSlot?

    private let mainTabs: [LiquidTabItem<MainTab>] = [
        LiquidTabItem(id: .home, title: "خانه", systemImage: "house.fill"),
        LiquidTabItem(id: .training, title: "تمرین", systemImage: "dumbbell.fill"),
        LiquidTabItem(id: .nutrition, title: "تغذیه", systemImage: "fork.knife"),
        LiquidTabItem(id: .progress, title: "پیشرفت", systemImage: "chart.line.uptrend.xyaxis"),
    ]

    public var body: some View {
        ZStack {
            GampetooMeshBackground()

            if !store.isSignedIn {
                AuthSetupView()
            } else {
                signedInShell
            }
        }
        .preferredColorScheme(.dark)
        .environment(\.layoutDirection, .rightToLeft)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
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
        }
    }

    private var signedInShell: some View {
        ZStack(alignment: .bottom) {
            Group {
                switch activeTab {
                case .home:
                    HomeView(
                        onOpenWorkout: { activeTab = .training },
                        onOpenMenu: { menuOpen = true }
                    )
                case .training:
                    TrainingTabView()
                case .nutrition:
                    NutritionTabView()
                case .progress:
                    ProgressTabView()
                }
            }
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
                        .init(title: "ثبت وعده", emoji: "🍽️") {
                            quickAddOpen = false
                            quickMealSlot = SeedDataLoader.shared.mealSlots.first ?? MealSlot.dailyModeSlot
                        },
                        .init(title: "ثبت آب (+۱)", emoji: "💧") {
                            quickAddOpen = false
                            store.logWater(1)
                            GampetooHaptics.success()
                        },
                        .init(title: "برنامه تمرین", emoji: "🏋️") {
                            quickAddOpen = false
                            activeTab = .training
                        },
                        .init(title: "پیشرفت", emoji: "📈") {
                            quickAddOpen = false
                            activeTab = .progress
                        },
                    ])
                    .transition(.scale(scale: 0.88, anchor: .bottomLeading).combined(with: .opacity))
                }

                HStack(spacing: 10) {
                    IosLiquidBubbleBar(
                        items: mainTabs,
                        selection: Binding(
                            get: { activeTab },
                            set: { next in
                                quickAddOpen = false
                                activeTab = next
                            }
                        ),
                        height: 62
                    )

                    IosLiquidGlassOrbButton(isOpen: quickAddOpen) {
                        withAnimation(.spring(response: 0.30, dampingFraction: 0.78)) {
                            quickAddOpen.toggle()
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 10)
        }
        .sheet(isPresented: $menuOpen) {
            SideMenuSheet()
                .environment(store)
        }
        .sheet(item: $quickMealSlot) { slot in
            AddFoodSheetView(mealSlot: slot, dateISO: DateUtility.todayLocalISO())
                .environment(store)
        }
    }

    /// Writes the exact same `gampetoo_widget_snapshot_v1` JSON to `group.com.gampetoo.app`
    /// so the existing WidgetKit & Watch extensions stay 100% live in sync.
    private func pushWidgetSnapshot() {
        guard store.isSignedIn, let resolved = store.todaysWorkout else { return }
        let payload: [String: Any] = [
            "date": DateUtility.todayLocalISO(),
            "workoutTitle": resolved.title,
            "workoutActivity": resolved.activity,
            "workoutCompleted": resolved.completed,
            "completedExercises": resolved.exercises.filter { resolved.checkedIds.contains($0.id) }.count,
            "totalExercises": resolved.exercises.count,
            "caloriesConsumed": store.todaysCalories,
            "caloriesTarget": store.calorieTarget ?? 0,
            "proteinGrams": store.todaysProtein,
            "proteinTarget": 150,
            "waterGlasses": store.todaysWaterGlasses,
            "waterGoal": store.waterGoal,
        ]
        if let data = try? JSONSerialization.data(withJSONObject: payload),
           let defaults = UserDefaults(suiteName: "group.com.gampetoo.app") {
            defaults.set(data, forKey: "gampetoo_widget_snapshot_v1")
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
}
