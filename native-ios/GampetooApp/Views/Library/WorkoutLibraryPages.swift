import SwiftUI
import GampetooCore

/// Round 36pt glass back button (`glass-chip h-9 w-9 rounded-full` + lucide ChevronRight -> SF `chevron.right`).
struct LibraryBackButton: View {
    let action: () -> Void
    var body: some View {
        Button {
            GampetooHaptics.light()
            action()
        } label: {
            Image(systemName: "chevron.right")
                .font(.system(size: 16, weight: .semibold))
                .environment(\.layoutDirection, .leftToRight)
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .gampetooGlassChip(cornerRadius: 18)
                .contentShape(Circle())
        }
        .buttonStyle(GampetooPressScaleStyle())
        .accessibilityLabel("بازگشت")
    }
}

/// Port of `WorkoutTaxonomyGrid.tsx`: two square glass cards per row (gap 12, radius 24, emoji 30, label 14 semibold).
struct WorkoutTaxonomyGridView: View {
    let nodes: [WorkoutTaxonomyNode]
    let onSelect: (WorkoutTaxonomyNode) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            ForEach(nodes) { node in
                Button {
                    GampetooHaptics.light()
                    onSelect(node)
                } label: {
                    VStack(spacing: 8) {
                        Text(node.icon).font(.system(size: 30))
                        Text(node.title)
                            .font(GampetooFont.font(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .aspectRatio(1, contentMode: .fit)
                    .gampetooGlassPanel(cornerRadius: 24)
                    .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                }
                .buttonStyle(GampetooPressScaleStyle())
            }
        }
    }
}

/// Port of `WorkoutLibraryPage.tsx` ("کتابخانه تمرین‌ها", `/settings/workouts`).
///
/// - `onOpenCategory` receives the taxonomy path of the tapped root category (e.g. `["strength"]`);
///   push `WorkoutCategoryPageView(path:...)` with it.
/// - `onOpenWorkout` fires only if a root node is itself a leaf (none today).
public struct WorkoutLibraryPageView: View {
    let onBack: () -> Void
    let onOpenCategory: ([String]) -> Void
    let onOpenWorkout: (String) -> Void

    public init(
        onBack: @escaping () -> Void,
        onOpenCategory: @escaping ([String]) -> Void,
        onOpenWorkout: @escaping (String) -> Void
    ) {
        self.onBack = onBack
        self.onOpenCategory = onOpenCategory
        self.onOpenWorkout = onOpenWorkout
    }

    public var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 16) {
                ZStack {
                    Text("کتابخانه تمرین‌ها")
                        .font(GampetooFont.font(size: 24, weight: .bold))
                        .foregroundStyle(.white)
                    HStack {
                        LibraryBackButton(action: onBack)
                        Spacer()
                    }
                }
                WorkoutTaxonomyGridView(nodes: SeedDataLoader.shared.workoutTaxonomy) { node in
                    if node.isLeaf, let id = node.workoutId { onOpenWorkout(id) } else { onOpenCategory([node.id]) }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 40)
            .padding(.bottom, 20)
        }
        .environment(\.layoutDirection, .rightToLeft)
    }
}

/// Port of `WorkoutCategoryPage.tsx` (`/settings/workouts/browse/*`), any depth of the taxonomy.
///
/// - `path`: ids from the root to the branch being shown.
/// - `onOpenCategory`: a child branch was tapped; receives its full path.
/// - `onOpenWorkout`: a leaf was tapped; receives its `workoutId`.
public struct WorkoutCategoryPageView: View {
    let path: [String]
    let onBack: () -> Void
    let onOpenCategory: ([String]) -> Void
    let onOpenWorkout: (String) -> Void

    public init(
        path: [String],
        onBack: @escaping () -> Void,
        onOpenCategory: @escaping ([String]) -> Void,
        onOpenWorkout: @escaping (String) -> Void
    ) {
        self.path = path
        self.onBack = onBack
        self.onOpenCategory = onOpenCategory
        self.onOpenWorkout = onOpenWorkout
    }

    public var body: some View {
        let node = WorkoutTaxonomyBrowser.findNode(path: path, in: SeedDataLoader.shared.workoutTaxonomy)
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 16) {
                ZStack {
                    Text(node.flatMap { $0.isLeaf ? nil : $0.title } ?? "")
                        .font(GampetooFont.font(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 44)
                    HStack {
                        LibraryBackButton(action: onBack)
                        Spacer()
                    }
                }
                if let node, !node.isLeaf {
                    WorkoutTaxonomyGridView(nodes: node.children ?? []) { child in
                        if child.isLeaf {
                            if let id = child.workoutId { onOpenWorkout(id) }
                        } else {
                            onOpenCategory(path + [child.id])
                        }
                    }
                } else {
                    Text("این بخش پیدا نشد.")
                        .font(GampetooFont.font(size: 16))
                        .foregroundStyle(.white)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 40)
            .padding(.bottom, 20)
        }
        .environment(\.layoutDirection, .rightToLeft)
    }
}

/// Self-contained navigation over the three library pages, with deep-link support.
///
/// - `selectedWorkoutId == nil`: opens the library root (`/settings/workouts`).
/// - `selectedWorkoutId != nil`: opens that workout's detail page directly (`/settings/workouts/<type>`, used by the
///   training tab's "تغییر تمرین‌ها و ست‌ها"); Back from it calls `onExit`, like the web's history back.
/// `onExit` is called when the user backs out of the first page. Give the view a new `.id(...)` to re-target it.
public struct WorkoutLibraryFlowView: View {
    enum Page: Equatable {
        case library
        case category([String])
        case workout(String)
    }

    @State private var stack: [Page]
    let onExit: () -> Void

    public init(selectedWorkoutId: String? = nil, onExit: @escaping () -> Void) {
        self._stack = State(initialValue: [selectedWorkoutId.map(Page.workout) ?? .library])
        self.onExit = onExit
    }

    private func back() {
        if stack.count > 1 { stack.removeLast() } else { onExit() }
    }

    public var body: some View {
        page.gampetooSwipeBack(onBack: back)
    }

    @ViewBuilder
    private var page: some View {
        switch stack.last ?? .library {
        case .library:
            WorkoutLibraryPageView(
                onBack: back,
                onOpenCategory: { stack.append(.category($0)) },
                onOpenWorkout: { stack.append(.workout($0)) })
        case .category(let path):
            WorkoutCategoryPageView(
                path: path, onBack: back,
                onOpenCategory: { stack.append(.category($0)) },
                onOpenWorkout: { stack.append(.workout($0)) })
            .id(path)
        case .workout(let id):
            WorkoutDetailPageView(workoutId: id, onBack: back).id(id)
        }
    }
}
