import SwiftUI
import GampetooCore

/// Shared bits of the training-tab sheets (web: `glass-action`, `ghost-action`, `Toggle.tsx`).

/// `w-full glass-action [glass-action-static] rounded-2xl py-3 font-bold text-white`.
/// The `-static` variant has no press feedback on iOS (bg returns to 11%, no scale), so this is a plain button.
struct TrainingPrimaryButton: View {
    let title: String
    var fontSize: CGFloat = 16
    var verticalPadding: CGFloat = 12
    var cornerRadius: CGFloat = 16
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(GampetooFont.font(size: fontSize, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, verticalPadding)
                .gampetooGlassAction(cornerRadius: cornerRadius)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// `ghost-action w-full rounded-2xl py-3 font-medium text-white`: transparent, 1px dashed white/30 outline.
struct TrainingGhostButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(GampetooFont.font(size: 16, weight: .medium))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.30), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Port of `Toggle.tsx`: 44x24 track (lime when on, white/20 off), 20pt white thumb anchored at the
/// RTL start (right) edge that slides left by 20pt when on, 200ms; light haptic on tap.
public struct GampetooLimeToggle: View {
    public let isOn: Bool
    public let onChange: () -> Void

    /// - Parameters:
    ///   - isOn: current state.
    ///   - onChange: called on tap (the caller flips its own state), like the web's `onChange`.
    public init(isOn: Bool, onChange: @escaping () -> Void) {
        self.isOn = isOn
        self.onChange = onChange
    }

    public var body: some View {
        Button {
            GampetooHaptics.light()
            onChange()
        } label: {
            ZStack(alignment: .leading) {
                Capsule().fill(isOn ? GampetooColors.avocadoLime : Color.white.opacity(0.20))
                Circle()
                    .fill(.white)
                    .frame(width: 20, height: 20)
                    .shadow(color: .black.opacity(0.10), radius: 3, x: 0, y: 2)
                    .shadow(color: .black.opacity(0.10), radius: 1.5, x: 0, y: 1)
                    // physical: off = right edge (2pt inset), on = shifted 20pt left
                    .offset(x: isOn ? 2 : 22)
            }
            .frame(width: 44, height: 24)
            .environment(\.layoutDirection, .leftToRight)
            .animation(.easeInOut(duration: 0.2), value: isOn)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(isOn ? "روشن" : "خاموش")
    }
}

enum TrainingFa {
    static func digits(_ n: Int) -> String { DateUtility.toPersianDigits(String(n)) }
}
