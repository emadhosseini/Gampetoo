import SwiftUI
import GampetooCore

/// Port of `VariantAssignModal.tsx` ("چند حالت برنامه برای این روز"): choose which saved plans of a workout a program
/// day rotates between (default plan + variants). At least one plan always stays selected. Choosing 2+ makes the
/// workout page ask which one to do on that day.
///
/// Full-size overlay:
/// ```swift
/// .overlay {
///     VariantAssignSheet(isPresented: $open, workoutId: day.workoutId,
///                        initialSelected: day.assignedVariantIds) { ids in saveDay(ids) }
/// }
/// ```
/// `onSave` receives the chosen ids (`"default"` is the base plan); the sheet closes itself after saving.
/// Renders nothing when `workoutId` is nil. Selection resets to `initialSelected` each time it opens.
public struct VariantAssignSheet: View {
    @Binding var isPresented: Bool
    let workoutId: String?
    let initialSelected: [String]?
    let onSave: ([String]) -> Void

    public init(
        isPresented: Binding<Bool>,
        workoutId: String?,
        initialSelected: [String]?,
        onSave: @escaping ([String]) -> Void
    ) {
        self._isPresented = isPresented
        self.workoutId = workoutId
        self.initialSelected = initialSelected
        self.onSave = onSave
    }

    public var body: some View {
        Color.clear
            .gampetooModal(isPresented: Binding(
                get: { isPresented && workoutId != nil },
                set: { isPresented = $0 }
            )) {
                if let workoutId {
                    VariantAssignCard(
                        workoutId: workoutId, initialSelected: initialSelected,
                        onSave: { ids in onSave(ids); isPresented = false },
                        close: { isPresented = false })
                }
            }
            .allowsHitTesting(isPresented && workoutId != nil)
    }
}

private struct VariantAssignCard: View {
    let workoutId: String
    let onSave: ([String]) -> Void
    let close: () -> Void

    @Environment(GampetooStore.self) private var store
    @State private var selected: [String]

    init(workoutId: String, initialSelected: [String]?, onSave: @escaping ([String]) -> Void, close: @escaping () -> Void) {
        self.workoutId = workoutId
        self.onSave = onSave
        self.close = close
        self._selected = State(initialValue: VariantAssignSelection.initial(from: initialSelected))
    }

    private var username: String { store.currentUsername ?? "" }
    private var variants: [WorkoutVariant] { store.workoutEngine.getVariants(for: workoutId, username: username) }

    var body: some View {
        VStack(spacing: 16) {
            Text("چند حالت برنامه برای این روز")
                .font(GampetooFont.font(size: 18, weight: .bold))
                .foregroundStyle(.white)

            Text("اگه بیشتر از یکی انتخاب کنی، وقتی این روز برسه ازت می‌پرسه کدوم رو می‌خوای انجام بدی.")
                .font(GampetooFont.font(size: 12))
                .lineSpacing(4.8)
                .foregroundStyle(.white.opacity(0.6))
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 8) {
                row(label: WorkoutPlanNames(store: store.kvStore).defaultPlanName(workoutId: workoutId, username: username),
                    id: WorkoutVariant.defaultId)
                ForEach(variants) { v in row(label: v.name, id: v.id) }
            }

            if variants.isEmpty {
                Text("هنوز پلن دیگه‌ای برای این تمرین نساختی — از صفحه‌ی خود تمرین، کنار «برنامه پیش‌فرض» دکمه‌ی + رو بزن.")
                    .font(GampetooFont.font(size: 12))
                    .foregroundStyle(.white.opacity(0.5))
                    .fixedSize(horizontal: false, vertical: true)
            }

            TrainingPrimaryButton(title: "ذخیره") { onSave(selected) }
            TrainingGhostButton(title: "بستن", action: close)
        }
    }

    private func row(label: String, id: String) -> some View {
        let checked = selected.contains(id)
        return Button {
            selected = VariantAssignSelection.toggled(selected, id: id)
        } label: {
            HStack {
                Text(label)
                    .font(GampetooFont.font(size: 14, weight: .medium))
                    .foregroundStyle(.white)
                Spacer(minLength: 0)
                if checked {
                    Image(systemName: "checkmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity)
            .gampetooGlassChip(cornerRadius: 12)
            .overlay {
                if checked {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(GampetooColors.avocadoYellow.opacity(0.12))
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(GampetooColors.avocadoYellow.opacity(0.9), lineWidth: 1.5)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
