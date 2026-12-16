import SwiftUI
import UIKit

/// Port of `src/components/SwipeBackGesture.tsx`.
///
/// Usage (apply to a pushed/sub page, NOT to root tab pages — the web skips
/// `/`, `/daily-program`, `/progress`, `/daily-log`; pass `isEnabled: false` there):
///
///     SomePage().gampetooSwipeBack(onBack: { dismiss() })
///
/// Behaviour (identical constants to the web):
/// - A 28pt strip on the *physical* left edge (the right edge belongs to the side menu).
/// - Locks after 10pt of movement: horizontal only if dx > 0 and |dy| <= 1.15 * |dx|;
///   otherwise the gesture is ignored for the rest of the touch.
/// - Visual drag clamps to 0...108pt. Light haptic when crossing 64pt (re-arms below 52pt).
/// - Triggers back on release at dx >= 64, or a fast flick: dx >= 36 within 220ms.
///   (Haptic fires on release if it did not already fire while dragging.)
/// - Indicator: 44pt glass-chip circle with `chevron.right`, shown when dragX > 6, translated to
///   `round(dragX*0.38) - 18`, scaled `0.82 + progress*0.2`, opacity `min(1, progress*1.15)`;
///   when ready it gets a lime border/fill/foreground, otherwise a white 25% border.
public extension View {
    func gampetooSwipeBack(isEnabled: Bool = true, onBack: @escaping () -> Void) -> some View {
        modifier(GampetooSwipeBackModifier(isEnabled: isEnabled, onBack: onBack))
    }
}

private struct GampetooSwipeBackModifier: ViewModifier {
    let isEnabled: Bool
    let onBack: () -> Void

    private static let edgeStripWidth: CGFloat = 28
    private static let lockThreshold: CGFloat = 10
    private static let triggerDistance: CGFloat = 64
    private static let fastFlickDistance: CGFloat = 36
    private static let fastFlickMaxSeconds: TimeInterval = 0.220
    private static let maxVisualDrag: CGFloat = 108

    private enum Lock { case horizontal, vertical }

    @State private var dragX: CGFloat = 0
    @State private var lock: Lock?
    @State private var crossed = false
    @State private var startTime: Date?

    func body(content: Content) -> some View {
        content.overlay {
            if isEnabled {
                // Physical left edge regardless of the RTL root.
                ZStack(alignment: .leading) {
                    Color.clear
                        .frame(width: Self.edgeStripWidth)
                        .frame(maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .gesture(dragGesture)

                    if dragX > 6 { indicator }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .environment(\.layoutDirection, .leftToRight)
            }
        }
    }

    private var progress: CGFloat { min(1, dragX / Self.triggerDistance) }
    private var ready: Bool { dragX >= Self.triggerDistance }

    private var indicator: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 20, weight: .regular))
            .foregroundStyle(ready ? GampetooColors.avocadoLime : .white)
            .frame(width: 44, height: 44)
            .gampetooGlassChip(cornerRadius: 22)
            .background(Circle().fill(ready ? GampetooColors.avocadoLime.opacity(0.25) : .clear))
            .overlay(
                Circle().strokeBorder(
                    ready ? GampetooColors.avocadoLime.opacity(0.60) : Color.white.opacity(0.25),
                    lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.25), radius: 8, x: 0, y: 4)
            .scaleEffect(0.82 + progress * 0.2)
            .opacity(min(1, progress * 1.15))
            .offset(x: (dragX * 0.38).rounded() - 18)
            .allowsHitTesting(false)
            .animation(.easeOut(duration: 0.15), value: ready)
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { value in
                if startTime == nil { startTime = value.time }
                let dx = value.translation.width
                let dy = value.translation.height

                if lock == nil {
                    if abs(dx) < Self.lockThreshold && abs(dy) < Self.lockThreshold { return }
                    if dx <= 0 || abs(dy) > abs(dx) * 1.15 {
                        lock = .vertical
                        return
                    }
                    lock = .horizontal
                }
                guard lock == .horizontal else { return }

                let clamped = max(0, min(Self.maxVisualDrag, dx))
                dragX = clamped

                if !crossed && clamped >= Self.triggerDistance {
                    crossed = true
                    GampetooHaptics.light()
                } else if crossed && clamped < Self.triggerDistance - 12 {
                    crossed = false
                }
            }
            .onEnded { value in
                let dx = max(0, value.translation.width)
                let elapsed = value.time.timeIntervalSince(startTime ?? value.time)
                let trigger = lock == .horizontal
                    && (dx >= Self.triggerDistance
                        || (dx >= Self.fastFlickDistance && elapsed <= Self.fastFlickMaxSeconds))
                let hadHaptic = crossed

                lock = nil
                crossed = false
                startTime = nil
                withAnimation(.easeOut(duration: 0.15)) { dragX = 0 }

                if trigger {
                    if !hadHaptic { GampetooHaptics.light() }
                    onBack()
                }
            }
    }
}
