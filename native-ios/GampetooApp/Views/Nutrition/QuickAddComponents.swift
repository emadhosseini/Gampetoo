import SwiftUI
import GampetooCore

/// Shared button/field styles for the quick-add food modals (web: `glass-action`, `selector-pill`,
/// `ghost-action`, `glass-chip`). Kept in one file so the modals stay visually in sync.

/// `w-full glass-action rounded-2xl py-3 font-bold text-white` (disabled: opacity 40%).
struct QAPrimaryButton: View {
    let title: String
    var disabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(GampetooFont.font(size: 16, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .gampetooGlassAction(cornerRadius: 16)
        }
        .buttonStyle(GampetooPressScaleStyle())
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1)
    }
}

/// `glass-tap selector-pill flex items-center justify-center gap-2 rounded-2xl py-3 font-bold`.
struct QAPillButton: View {
    let title: String
    var systemImage: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(GampetooColors.avocadoYellow)
                }
                Text(title)
                    .font(GampetooFont.font(size: 16, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .gampetooSelectorPill(cornerRadius: 16)
        }
        .buttonStyle(GampetooPressScaleStyle())
    }
}

/// `ghost-action w-full rounded-2xl py-3 font-medium` — dashed white 30% outline, no fill.
struct QAGhostButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(GampetooFont.font(size: 16, weight: .medium))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.30), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(GampetooPressScaleStyle())
    }
}

/// Modal heading with optional leading icon (`flex items-center justify-center gap-2 text-lg font-bold`).
struct QAHeading: View {
    let text: String
    var systemImage: String?

    var body: some View {
        HStack(spacing: 8) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(GampetooColors.avocadoYellow)
            }
            Text(text)
                .font(GampetooFont.font(size: 18, weight: .bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Dismisses the software keyboard (web `dismissKeyboard`).
func qaDismissKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}
