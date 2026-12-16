import SwiftUI
import GampetooCore

/// One tab of `GampetooPillTabBar` (web: `PillTabBarItem`; `systemImage` replaces the lucide icon).
public struct GampetooPillTabItem<ID: Hashable>: Identifiable {
    public let id: ID
    public let title: String
    public let systemImage: String

    public init(id: ID, title: String, systemImage: String) {
        self.id = id
        self.title = title
        self.systemImage = systemImage
    }

    /// The two tabs of `DailyProgramPage.tsx` (iOS branch): "برنامه تمرینی" (Dumbbell) and "فعالیت" (Activity).
    public static func trainingTabs(workout: ID, activity: ID) -> [GampetooPillTabItem<ID>] {
        [
            GampetooPillTabItem(id: workout, title: "برنامه تمرینی", systemImage: "dumbbell"),
            GampetooPillTabItem(id: activity, title: "فعالیت", systemImage: "waveform.path.ecg"),
        ]
    }
}

/// Port of `PillTabBar.tsx` (native-iOS branch): `px-5.25 pt-10` wrapper, `max-w-md` centred,
/// a 56pt Liquid Glass dock whose lens glides to the active tab (tap) or tracks the finger (scrub, with a
/// selection haptic per tab boundary). Label: 12pt bold, icon 18pt (heavier when active), gap 6;
/// active = avocado-yellow, inactive = white/80.
///
/// ```swift
/// GampetooPillTabBar(items: GampetooPillTabItem.trainingTabs(workout: .workout, activity: .activity),
///                    selection: $tab)
/// ```
public struct GampetooPillTabBar<ID: Hashable>: View {
    public let items: [GampetooPillTabItem<ID>]
    @Binding public var selection: ID
    public var topPadding: CGFloat

    @Namespace private var lens
    @State private var isDragging = false
    @State private var hoveredId: ID?

    /// - Parameters:
    ///   - items: tabs in logical order (first = rightmost under RTL).
    ///   - selection: the active tab id.
    ///   - topPadding: web `pt-10` (40pt) by default.
    public init(items: [GampetooPillTabItem<ID>], selection: Binding<ID>, topPadding: CGFloat = 40) {
        self.items = items
        self._selection = selection
        self.topPadding = topPadding
    }

    private var effectiveId: ID { hoveredId ?? selection }
    private static var barHeight: CGFloat { 56 }

    public var body: some View {
        bar
            .frame(maxWidth: 448)
            .padding(.horizontal, 21)
            .padding(.top, topPadding)
            .frame(maxWidth: .infinity)
    }

    private var bar: some View {
        GeometryReader { geo in
            let count = max(items.count, 1)
            let slotWidth = geo.size.width / CGFloat(count)

            HStack(spacing: 0) {
                ForEach(items) { item in
                    let isActive = item.id == effectiveId
                    Button {
                        guard selection != item.id else { return }
                        GampetooHaptics.selection()
                        withAnimation(.interpolatingSpring(mass: 0.8, stiffness: 420, damping: 32)) {
                            selection = item.id
                        }
                    } label: {
                        ZStack {
                            if isActive { lensShape.matchedGeometryEffect(id: "pill-lens", in: lens) }
                            HStack(spacing: 6) {
                                Image(systemName: item.systemImage)
                                    .font(.system(size: 18, weight: isActive ? .semibold : .regular))
                                Text(item.title)
                                    .font(GampetooFont.font(size: 12, weight: .bold))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(isActive ? GampetooColors.avocadoYellow : Color.white.opacity(0.80))
                            .animation(.easeOut(duration: 0.15), value: isActive)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.title)
                }
            }
            .gesture(
                DragGesture(minimumDistance: 6)
                    .onChanged { value in
                        isDragging = true
                        let x = min(max(0, value.location.x), geo.size.width - 1)
                        let visualIdx = Int(x / slotWidth)
                        // RTL: rightmost slot is logical index 0.
                        let idx = max(0, min(items.count - 1, (items.count - 1) - visualIdx))
                        let candidate = items[idx].id
                        if hoveredId != candidate {
                            GampetooHaptics.selection()
                            withAnimation(.interpolatingSpring(mass: 0.8, stiffness: 420, damping: 32)) {
                                hoveredId = candidate
                            }
                        }
                    }
                    .onEnded { _ in
                        if let final = hoveredId, final != selection {
                            withAnimation(.interpolatingSpring(mass: 0.8, stiffness: 420, damping: 32)) {
                                selection = final
                            }
                        }
                        withAnimation(.easeOut(duration: 0.2)) {
                            hoveredId = nil
                            isDragging = false
                        }
                    }
            )
        }
        .frame(height: Self.barHeight - 8)
        .padding(4)
        .gampetooNavGlass(.dock, shape: Capsule(style: .continuous))
    }

    /// `.ios-glass-lens` / `.ios-glass-lens-dragging`.
    private var lensShape: some View {
        Capsule(style: .continuous)
            .fill(Color.white.opacity(isDragging ? 0.11 : 0.07))
            .overlay(Capsule(style: .continuous)
                .strokeBorder(Color.white.opacity(isDragging ? 0.18 : 0.12), lineWidth: 0.5))
            .overlay(Capsule(style: .continuous).strokeBorder(
                LinearGradient(stops: [
                    .init(color: .white.opacity(isDragging ? 0.34 : 0.24), location: 0),
                    .init(color: .clear, location: 0.35),
                ], startPoint: .top, endPoint: .bottom), lineWidth: 0.75))
            .shadow(color: .black.opacity(isDragging ? 0.32 : 0.26), radius: 4, x: 0, y: 2)
            .padding(.vertical, 4)
            .padding(.horizontal, 2)
    }
}
