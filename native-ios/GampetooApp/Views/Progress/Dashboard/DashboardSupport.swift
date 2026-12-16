import SwiftUI
import GampetooCore

/// Shared helpers for the progress dashboard cards and goal modals.
/// (Web: `toFaDigits`, `.glass-selected` / `.glass-chip` choice buttons, `.border-t border-white/10` dividers.)

/// `toFaDigits(value)` for a number: integers print plain, fractions keep their "." (e.g. "۷۲.۵").
func dashFa(_ value: Double) -> String {
    let rounded = (value * 100).rounded() / 100
    let text = rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)
    return DateUtility.toPersianDigits(text)
}

func dashFa(_ value: Int) -> String { DateUtility.toPersianDigits(String(value)) }

extension GampetooStore {
    /// A `CalorieGoalEngine` whose writes mark the synced keys as changed and bump `revision`.
    @MainActor func makeCalorieGoalEngine() -> CalorieGoalEngine {
        let notify: (String, String) -> Void = { [weak self] _, baseKey in
            Task { @MainActor in self?.notifyMutation(baseKey: baseKey) }
        }
        return CalorieGoalEngine(
            store: kvStore,
            weightEngine: WeightEngine(store: kvStore, onUserMutation: notify),
            dailyLog: makeDailyLogEngine(),
            onUserMutation: notify)
    }

    @MainActor func makeWeightEngine() -> WeightEngine {
        WeightEngine(store: kvStore) { [weak self] _, baseKey in
            Task { @MainActor in self?.notifyMutation(baseKey: baseKey) }
        }
    }
}

/// `border-t border-white/10` (1pt white 10% line) used between dashboard sections.
struct DashDivider: View {
    var body: some View {
        Rectangle().fill(Color.white.opacity(0.10)).frame(height: 1)
    }
}

/// Selection background of the goal modals' choice buttons: `.glass-selected` (white 22% + 1.5pt white 55% ring)
/// when active, `.glass-chip` otherwise.
struct DashChoiceBackground: ViewModifier {
    let selected: Bool
    var cornerRadius: CGFloat = 12

    func body(content: Content) -> some View {
        content.background {
            if selected {
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).fill(Color.white.opacity(0.22))
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.55), lineWidth: 1.5)
                }
            } else {
                Color.clear.gampetooGlassChip(cornerRadius: cornerRadius)
            }
        }
    }
}

extension View {
    func dashChoiceBackground(selected: Bool, cornerRadius: CGFloat = 12) -> some View {
        modifier(DashChoiceBackground(selected: selected, cornerRadius: cornerRadius))
    }
}

/// `flex-1 rounded-xl px-2 py-3 text-center` choice button (title `text-sm font-bold`, optional 10pt hint).
struct DashChoiceButton: View {
    let title: String
    var hint: String?
    let active: Bool
    let action: () -> Void

    var body: some View {
        Button {
            GampetooHaptics.selection()
            action()
        } label: {
            VStack(spacing: 2) {
                Text(title)
                    .font(GampetooFont.font(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                if let hint {
                    Text(hint)
                        .font(GampetooFont.font(size: 10, weight: .regular))
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 8)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .dashChoiceBackground(selected: active)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Small round `.glass-chip` pencil button (`p-1 rounded-full`, 12pt icon) used beside target figures.
/// SF Symbol `pencil` stands in for lucide `Pencil`.
struct DashPencilChip: View {
    let accessibilityLabel: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "pencil")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.7))
                .frame(width: 20, height: 20)
                .gampetooGlassChip(cornerRadius: 10)
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }
}

/// Animated bar (`h-2.5 rounded-full bg-white/10`, fill `transition-[width] duration-500`).
struct DashProgressBar: View {
    let fraction: Double
    let color: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.10))
                Capsule().fill(color).frame(width: geo.size.width * CGFloat(fraction))
            }
            .animation(.timingCurve(0.4, 0, 0.2, 1, duration: 0.5), value: fraction)
        }
        .frame(height: 10)
        .clipShape(Capsule())
    }
}

/// Dashed "بستن" / solid "ذخیره" pair shared by the modals: web `glass-action` + `ghost-action`.
struct DashModalButtons: View {
    var saveTitle: String = "ذخیره"
    var saveDisabled = false
    let onSave: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            QAPrimaryButton(title: saveTitle, disabled: saveDisabled) {
                GampetooHaptics.success()
                onSave()
            }
            QAGhostButton(title: "بستن") {
                GampetooHaptics.light()
                onClose()
            }
        }
    }
}
