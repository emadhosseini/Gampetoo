import SwiftUI
import UIKit

/// Mirror of `data-no-tab-swipe="true"`: a descendant (slide-to-complete, text fields, horizontal scrollers)
/// flags itself while a touch is on it so the enclosing `GampetooSwipeablePages` ignores that gesture.
public final class GampetooPagerGestureLock {
    public var isLocked = false
    public init() {}
}

private struct GampetooPagerLockKey: EnvironmentKey {
    static let defaultValue = GampetooPagerGestureLock()
}

public extension EnvironmentValues {
    var gampetooPagerLock: GampetooPagerGestureLock {
        get { self[GampetooPagerLockKey.self] }
        set { self[GampetooPagerLockKey.self] = newValue }
    }
}

private struct GampetooNoTabSwipeModifier: ViewModifier {
    @Environment(\.gampetooPagerLock) private var lock
    func body(content: Content) -> some View {
        content.simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in lock.isLocked = true }
                .onEnded { _ in lock.isLocked = false }
        )
    }
}

public extension View {
    /// `data-no-tab-swipe`: touches that start on this view never page the enclosing `GampetooSwipeablePages`.
    func gampetooNoTabSwipe() -> some View { modifier(GampetooNoTabSwipeModifier()) }
}

/// Port of `SwipeableTabView.tsx`: two (or more) sibling panels laid out side by side in a clipped viewport;
/// the track follows the finger 1:1, rubber-bands past the ends (0.22), commits on 24% of the width (max 72pt)
/// or a fast flick (>=24pt at >=0.35pt/ms), and settles with the web's pager spring
/// (stiffness 380, damping 36, mass 0.85, finger velocity carried over).
///
/// - RTL aware: logical index 0 sits on the right, so pulling right reveals the next panel.
/// - A 28pt strip at both screen edges is left untouched (right-edge SideMenu / left-edge back swipe).
/// - Like the web, inactive panels collapse to height 0 once settled so a tall inactive panel never adds dead
///   scroll space. Place this inside ONE outer vertical `ScrollView` (the page scrolls as a whole, header
///   included); panels themselves should be plain stacks, not nested ScrollViews.
///
/// ```swift
/// GampetooSwipeablePages(ids: [TrainingSubTab.workout, .activity], selection: $subTab) { id in
///     switch id {
///     case .workout: WorkoutPanel()
///     case .activity: ActivityPanel()
///     }
/// }
/// ```
public struct GampetooSwipeablePages<ID: Hashable, Content: View>: View {
    public let ids: [ID]
    @Binding public var selection: ID
    private let content: (ID) -> Content

    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.gampetooPagerLock) private var lock

    @State private var width: CGFloat = UIScreen.main.bounds.width
    /// Resting track position (animated); `dragDX` is added while a finger is down.
    @State private var x: CGFloat = 0
    @State private var dragDX: CGFloat = 0
    @State private var isDragging = false
    @State private var transitioning = false
    @State private var settleTask: Task<Void, Never>?
    @State private var gestureRejected = false
    @State private var axis: Axis?
    @State private var dragOrigin: CGFloat = 0

    private static var lockThreshold: CGFloat { 10 }
    private static var edgeGuard: CGFloat { 28 }
    private static var rubberBand: CGFloat { 0.22 }
    private static var spring: (mass: Double, stiffness: Double, damping: Double) { (0.85, 380, 36) }

    /// - Parameters:
    ///   - ids: panel ids in logical order (index 0 = first tab = rightmost under RTL).
    ///   - selection: the active panel id (also driven by swipes).
    ///   - content: builds the panel for an id.
    public init(ids: [ID], selection: Binding<ID>, @ViewBuilder content: @escaping (ID) -> Content) {
        self.ids = ids
        self._selection = selection
        self.content = content
    }

    private var isRTL: Bool { layoutDirection == .rightToLeft }
    private var activeIndex: Int { max(0, ids.firstIndex(of: selection) ?? 0) }
    private func visualIndex(_ logical: Int) -> Int { isRTL ? ids.count - 1 - logical : logical }
    private var visualIDs: [ID] { isRTL ? Array(ids.reversed()) : ids }

    private func restingX(for logical: Int) -> CGFloat { -CGFloat(visualIndex(logical)) * width }

    private var trackX: CGFloat {
        guard isDragging else { return x }
        let raw = x + dragDX
        let minX = -CGFloat(ids.count - 1) * width
        if raw > 0 { return raw * Self.rubberBand }
        if raw < minX { return minX + (raw - minX) * Self.rubberBand }
        return raw
    }

    private static var pagerAnimation: Animation {
        .interpolatingSpring(mass: spring.mass, stiffness: spring.stiffness, damping: spring.damping)
    }

    public var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(visualIDs, id: \.self) { id in
                let isActive = id == selection
                let collapse = !isActive && !transitioning && !isDragging
                content(id)
                    .environment(\.layoutDirection, layoutDirection)
                    .frame(width: width, alignment: .top)
                    .frame(minHeight: collapse ? 0 : UIScreen.main.bounds.height * 0.65, alignment: .top)
                    .frame(height: collapse ? 0 : nil, alignment: .top)
                    .opacity(collapse ? 0 : 1)
                    .allowsHitTesting(isActive && !isDragging)
                    .accessibilityHidden(!isActive)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .offset(x: trackX)
        .frame(width: width, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(GeometryReader { g in
            Color.clear.onChange(of: g.size.width, initial: true) { _, new in
                if new > 0 && abs(new - width) > 0.5 { width = new }
            }
        })
        .clipped()
        .contentShape(Rectangle())
        .simultaneousGesture(pagerGesture)
        .onAppear { snapWithoutAnimation() }
        .onChange(of: width) { _, _ in snapWithoutAnimation() }
        .onChange(of: selection) { _, _ in
            guard !isDragging else { return }
            let target = restingX(for: activeIndex)
            guard abs(x - target) >= 0.5 else { return } // already moved by a committed swipe
            beginSettle()
            withAnimation(Self.pagerAnimation) { x = target }
        }
    }

    private func snapWithoutAnimation() {
        var t = Transaction(animation: nil)
        t.disablesAnimations = true
        withTransaction(t) { x = restingX(for: activeIndex) }
    }

    private var pagerGesture: some Gesture {
        DragGesture(minimumDistance: Self.lockThreshold, coordinateSpace: .global)
            .onChanged { value in
                if axis == nil && !gestureRejected {
                    let screenW = UIScreen.main.bounds.width
                    let startX = value.startLocation.x
                    if ids.count < 2 || lock.isLocked || startX <= Self.edgeGuard || startX >= screenW - Self.edgeGuard
                        || abs(value.translation.height) * 1.25 >= abs(value.translation.width) {
                        gestureRejected = true
                        return
                    }
                    axis = .horizontal
                    dragOrigin = value.translation.width
                    settleTask?.cancel()
                    transitioning = true
                    isDragging = true
                }
                guard axis == .horizontal, !gestureRejected else { return }
                // Re-anchor at lock time so the first 10pt of travel don't jump the track.
                dragDX = value.translation.width - dragOrigin
            }
            .onEnded { value in
                defer { axis = nil; gestureRejected = false }
                guard axis == .horizontal else { return }
                finish(value)
            }
    }

    private func finish(_ value: DragGesture.Value) {
        let dx = value.translation.width - dragOrigin
        let vx = Self.velocityPerMs(value) // pt/ms
        let absDx = abs(dx)
        let threshold = min(72, width * 0.24)
        let isFlick = absDx >= 24 && abs(vx) >= 0.35 && (dx > 0) == (vx > 0)
        let shouldSwitch = absDx >= threshold || isFlick

        var next = activeIndex
        if shouldSwitch && dx != 0 {
            let step = isRTL ? (dx > 0 ? 1 : -1) : (dx < 0 ? 1 : -1)
            let cand = activeIndex + step
            if cand >= 0 && cand < ids.count { next = cand }
        }

        let target = restingX(for: next)
        let from = trackX
        let distance = target - from
        // initialVelocity is in "fractions of the remaining distance per second".
        let initial = abs(distance) > 1 ? Double((vx * 1000) / distance) : 0

        // Hand the finger's current visual position to the resting offset without animating...
        var t = Transaction(animation: nil)
        t.disablesAnimations = true
        withTransaction(t) {
            x = from
            dragDX = 0
            isDragging = false
        }
        // ...then spring to the target carrying the finger's velocity.
        let committed = next != activeIndex
        beginSettle()
        withAnimation(.interpolatingSpring(mass: Self.spring.mass, stiffness: Self.spring.stiffness,
                                           damping: Self.spring.damping, initialVelocity: initial)) {
            x = target
            if committed { selection = ids[next] }
        }
        if committed { GampetooHaptics.selection() }
    }

    private static func velocityPerMs(_ value: DragGesture.Value) -> CGFloat {
        // predictedEndTranslation ~ translation + velocity * 0.25s (SwiftUI's decay estimate).
        let predicted = value.predictedEndTranslation.width - value.translation.width
        return (predicted / 0.25) / 1000
    }

    /// `transitioning` keeps inactive panels expanded until the spring has settled (~0.45s).
    private func beginSettle() {
        transitioning = true
        settleTask?.cancel()
        settleTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 450_000_000)
            if !Task.isCancelled { transitioning = false }
        }
    }
}
