import SwiftUI
import UIKit
import GampetooCore

/// Port of `SlideToCompleteButton.tsx`: a 68pt-tall pill track (same height as the dock) with a stretching glass
/// capsule that starts as a 68pt circle and grows with the drag; the arrow rides its leading edge.
///
/// - Only a drag all the way to the end counts: releasing anywhere short snaps back (spring 420/38).
/// - On reaching the end: success haptic, capsule locks with a checkmark, `onReachEnd` fires 250ms later.
/// - The label ("text-sm font-bold", px-20) fades out over the first half of the travel.
/// - Touches on it are excluded from `GampetooSwipeablePages` (`data-no-tab-swipe`).
/// - It has no "go back" API: re-create it (`.id(resetKey)`) to snap the handle back, e.g. after the confirm popup
///   was cancelled — exactly like the web remounts it with `key`.
/// - Geometry is physical (handle starts at the left and travels right) regardless of layout direction.
public struct SlideToCompleteView: View {
    public let label: String
    public let onReachEnd: () -> Void

    @Environment(\.gampetooPagerLock) private var pagerLock
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var x: CGFloat = 0
    @State private var dragStartX: CGFloat?
    @State private var completed = false
    @State private var trackWidth: CGFloat = 0

    private static let handle: CGFloat = 68

    /// - Parameters:
    ///   - label: centred text on the track.
    ///   - onReachEnd: fired once, 250ms after the handle reached the end.
    public init(label: String, onReachEnd: @escaping () -> Void) {
        self.label = label
        self.onReachEnd = onReachEnd
    }

    private var maxDrag: CGFloat { max(trackWidth - Self.handle, 0) }
    private var labelOpacity: Double {
        if completed { return 0 }
        let half = max(maxDrag * 0.5, 1)
        return Double(max(0, min(1, 1 - x / half)))
    }

    private var snap: Animation {
        reduceMotion ? .linear(duration: 0) : .interpolatingSpring(mass: 1, stiffness: 420, damping: 38)
    }

    public var body: some View {
        ZStack(alignment: .leading) {
            // Stretching capsule: bg white/10, 30px backdrop blur, hairline sides.
            Capsule(style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(Capsule(style: .continuous).fill(Color.white.opacity(0.10)))
                .overlay(Capsule(style: .continuous)
                    .strokeBorder(Color(white: 0.86).opacity(0.30), lineWidth: 0.5))
                .frame(width: Self.handle + x, height: Self.handle)
                .allowsHitTesting(false)

            Text(label)
                .font(GampetooFont.font(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 80)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .opacity(labelOpacity)
                .allowsHitTesting(false)

            // Drag surface riding the capsule's leading edge; it only carries the icon.
            Image(systemName: completed ? "checkmark" : "arrow.right")
                .font(.system(size: 26, weight: .regular))
                .foregroundStyle(.white)
                .frame(width: Self.handle, height: Self.handle)
                .contentShape(Rectangle())
                .offset(x: x)
                .gesture(dragGesture)
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.handle)
        .clipShape(Capsule(style: .continuous))
        .gampetooGlassPanel(cornerRadius: Self.handle / 2)
        .environment(\.layoutDirection, .leftToRight)
        .background(GeometryReader { g in
            Color.clear.onChange(of: g.size.width, initial: true) { _, new in trackWidth = new }
        })
        .padding(.top, 24)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { complete() }
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { value in
                guard !completed else { return }
                pagerLock.isLocked = true
                if dragStartX == nil { dragStartX = x }
                x = min(max((dragStartX ?? 0) + value.translation.width, 0), maxDrag)
            }
            .onEnded { _ in
                pagerLock.isLocked = false
                dragStartX = nil
                guard !completed else { return }
                // Only 100% counts (1pt tolerance for sub-pixel rounding).
                if maxDrag > 0 && x >= maxDrag - 1 {
                    complete()
                } else {
                    withAnimation(snap) { x = 0 }
                }
            }
    }

    private func complete() {
        guard !completed else { return }
        completed = true
        GampetooHaptics.success()
        withAnimation(snap) { x = maxDrag }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 350_000_000) // spring settle + the web's 250ms hold
            onReachEnd()
        }
    }
}
