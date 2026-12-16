import SwiftUI
import GampetooCore

/// Port of `WorkoutCompleteModal.tsx`: the confirm popup shown after sliding to complete — workout title,
/// "خلاصه تمرین امروز" + `WorkoutSummaryView`, and (only when `calories > 0`) the burned-calorie estimate with an
/// "add to today's burned calories" toggle and the MET disclaimer. Buttons "تایید" / "انصراف".
///
/// Full-size overlay, place at the tab root:
/// ```swift
/// .overlay {
///     WorkoutCompleteSheet(isPresented: $confirmOpen, workoutTitle: workout.title,
///                          exercises: checkedCount, sets: checkedSets, calories: checkedCalories,
///                          addToActivity: $addCaloriesToActivity,
///                          onCancel: { confirmOpen = false; resetKey += 1 },   // remount the slider
///                          onConfirm: { confirmOpen = false; WorkoutCompletionService.completeWorkout(...) })
/// }
/// ```
/// A backdrop tap counts as cancel (`onCancel` is called; `isPresented` is flipped by the sheet too).
/// `onConfirm`/`onCancel` must close the sheet themselves (web contract).
public struct WorkoutCompleteSheet: View {
    @Binding var isPresented: Bool
    let workoutTitle: String
    let exercises: Int
    let sets: Int
    let calories: Int
    @Binding var addToActivity: Bool
    let onCancel: () -> Void
    let onConfirm: () -> Void

    /// - Parameters:
    ///   - isPresented: presentation flag.
    ///   - workoutTitle: heading.
    ///   - exercises: checked exercise count; `sets`: their summed set count.
    ///   - calories: estimated burn of the checked exercises (0 hides the calorie block).
    ///   - addToActivity: toggle state, kept by the page across cancel/reopen (defaults on in the web page).
    ///   - onCancel: cancel button / backdrop tap.
    ///   - onConfirm: "تایید".
    public init(
        isPresented: Binding<Bool>,
        workoutTitle: String,
        exercises: Int,
        sets: Int,
        calories: Int,
        addToActivity: Binding<Bool>,
        onCancel: @escaping () -> Void,
        onConfirm: @escaping () -> Void
    ) {
        self._isPresented = isPresented
        self.workoutTitle = workoutTitle
        self.exercises = exercises
        self.sets = sets
        self.calories = calories
        self._addToActivity = addToActivity
        self.onCancel = onCancel
        self.onConfirm = onConfirm
    }

    public var body: some View {
        Color.clear
            .gampetooModal(isPresented: Binding(
                get: { isPresented },
                set: { newValue in
                    // Only a backdrop tap writes here (to false): that is the web's `onClose={onCancel}`.
                    if newValue { isPresented = true } else { onCancel() }
                }
            )) { card }
            .allowsHitTesting(isPresented)
    }

    private var card: some View {
        VStack(spacing: 16) {
            Text(workoutTitle)
                .font(GampetooFont.font(size: 18, weight: .bold))
                .foregroundStyle(.white)

            Text("خلاصه تمرین امروز")
                .font(GampetooFont.font(size: 14))
                .foregroundStyle(.white.opacity(0.7))

            WorkoutSummaryView(exercises: exercises, sets: sets)

            if calories > 0 { calorieBlock }

            TrainingPrimaryButton(title: "تایید", action: onConfirm)
            TrainingGhostButton(title: "انصراف", action: onCancel)
        }
    }

    private var calorieBlock: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "flame")
                    .font(.system(size: 18))
                Text("کالری سوخته‌شده")
                    .font(GampetooFont.font(size: 14))
                    .opacity(0.7)
            }
            .foregroundStyle(.white)

            Text(TrainingFa.digits(calories))
                .font(GampetooFont.font(size: 24, weight: .bold))
                .foregroundStyle(.white)

            HStack(spacing: 12) {
                Text("به کالری سوخته‌شده‌ی امروز اضافه بشه")
                    .font(GampetooFont.font(size: 14))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                GampetooLimeToggle(isOn: addToActivity) { addToActivity.toggle() }
            }
            .padding(12)
            .gampetooGlassChip(cornerRadius: 16)

            Text("این عدد تخمینیه، نه اندازه‌گیری واقعی — بر اساس فرمول استاندارد MET، وزن ثبت‌شده‌ات و یک مدت‌زمان تقریبی برای هر ست حساب شده. بسته به شدت تمرینت و بدن خودت می‌تونه کم‌وبیش فرق کنه.")
                .font(GampetooFont.font(size: 12))
                .foregroundStyle(.white.opacity(0.6))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .gampetooGlassPanel(cornerRadius: 24)
    }
}
