import SwiftUI
import GampetooCore

/// Port of `WalkCompleteModal.tsx` (rest-day walk confirm): "پیاده‌روی امروز", a toggle row
/// "اضافه کردن کالری سوخته‌شده" that reveals a -/+ stepper (step 50, default 200) when on.
/// `onConfirm(nil)` = finish without logging calories (toggle left off), `onConfirm(n)` = log n kcal.
///
/// Full-size overlay, place at the tab root:
/// ```swift
/// .overlay {
///     WalkCompleteSheet(isPresented: $walkConfirmOpen,
///                       onCancel: { walkConfirmOpen = false; walkResetKey += 1 },
///                       onConfirm: { kcal in walkConfirmOpen = false
///                                    WorkoutCompletionService.finishWalk(store: store, calories: kcal) })
/// }
/// ```
/// Like the web component, its toggle / stepper state survives cancel and re-open. A backdrop tap = `onCancel`.
public struct WalkCompleteSheet: View {
    @Binding var isPresented: Bool
    let onCancel: () -> Void
    let onConfirm: (Int?) -> Void

    @State private var addCalories = false
    @State private var calories = 200

    private static let step = 50

    public init(isPresented: Binding<Bool>, onCancel: @escaping () -> Void, onConfirm: @escaping (Int?) -> Void) {
        self._isPresented = isPresented
        self.onCancel = onCancel
        self.onConfirm = onConfirm
    }

    public var body: some View {
        Color.clear
            .gampetooModal(isPresented: Binding(
                get: { isPresented },
                set: { newValue in if newValue { isPresented = true } else { onCancel() } }
            ), title: "پیاده‌روی امروز") { card }
            .allowsHitTesting(isPresented)
    }

    private var card: some View {
        VStack(spacing: 16) {
            HStack {
                Text("اضافه کردن کالری سوخته‌شده")
                    .font(GampetooFont.font(size: 14, weight: .medium))
                    .foregroundStyle(.white)
                Spacer(minLength: 8)
                GampetooLimeToggle(isOn: addCalories) { addCalories.toggle() }
            }
            .padding(12)
            .gampetooGlassChip(cornerRadius: 16)

            if addCalories {
                HStack {
                    stepper(system: "minus", label: "کم کردن") { calories = max(0, calories - Self.step) }
                    Spacer(minLength: 0)
                    Text(TrainingFa.digits(calories))
                        .font(GampetooFont.font(size: 24, weight: .bold))
                        .foregroundStyle(.white)
                    Spacer(minLength: 0)
                    stepper(system: "plus", label: "زیاد کردن") { calories += Self.step }
                }
                .padding(12)
                .gampetooSelectorPill(cornerRadius: 12)
            }

            TrainingPrimaryButton(title: "تایید") { onConfirm(addCalories ? calories : nil) }
            TrainingGhostButton(title: "انصراف", action: onCancel)
        }
    }

    private func stepper(system: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: system)
                .font(.system(size: 20, weight: .regular))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
