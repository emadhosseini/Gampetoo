import SwiftUI
import GampetooCore

/// Variant of `CompleteWorkoutButton.tsx`.
public enum CompleteWorkoutButtonStyleKind {
    /// Plain glass button ("اتمام تمرین" by default): `mt-6 glass-action w-full rounded-2xl py-4 text-lg font-semibold`.
    case primary
    /// Slide-to-confirm track (`SlideToCompleteView`).
    case accent
}

/// Port of `CompleteWorkoutButton.tsx`. Includes the web's own `mt-6` (24pt) top margin in both variants.
///
/// ```swift
/// CompleteWorkoutButtonView(label: "تمرین امروز رو انجام دادم 💪🏻", style: .accent) { confirmOpen = true }
///     .id(resetKey)   // bump resetKey on cancel to snap the slider back (web: key={resetKey})
/// CompleteWorkoutButtonView(label: "رفتن به کتابخانه تمرین‌ها") { openLibrary() }
/// ```
public struct CompleteWorkoutButtonView: View {
    public let label: String
    public let style: CompleteWorkoutButtonStyleKind
    public let onClick: () -> Void

    /// - Parameters:
    ///   - label: button text (default "اتمام تمرین").
    ///   - style: `.primary` (tap) or `.accent` (slide to the end to fire `onClick`).
    ///   - onClick: tap handler / slider reached the end.
    public init(label: String = "اتمام تمرین", style: CompleteWorkoutButtonStyleKind = .primary, onClick: @escaping () -> Void) {
        self.label = label
        self.style = style
        self.onClick = onClick
    }

    public var body: some View {
        switch style {
        case .accent:
            SlideToCompleteView(label: label, onReachEnd: onClick)
        case .primary:
            TrainingPrimaryButton(title: label, fontSize: 18, verticalPadding: 16, action: onClick)
                .padding(.top, 24)
        }
    }
}
