import SwiftUI
import GampetooCore

/// Port of `ManualMacroEntryModal.tsx` — title + calories/protein/carbs/fat; blank calories derive from macros (4/4/9).
struct ManualMacroEntryContent: View {
    let meal: MealSlot
    let onAdd: (LoggedFoodEntry) -> Void
    let onClose: () -> Void

    private enum Field: Hashable { case title, calories, protein, carbs, fat }

    @State private var title = ""
    @State private var calories = ""
    @State private var protein = ""
    @State private var carbs = ""
    @State private var fat = ""
    @FocusState private var focus: Field?

    private var eval: QuickAddSupport.ManualMacros {
        QuickAddSupport.evaluateManual(title: title, calories: calories, protein: protein, carbs: carbs, fat: fat)
    }

    var body: some View {
        let e = eval
        ScrollView {
            VStack(spacing: 16) {
                QAHeading(text: "ورود دستی ماکروها به وعده \(meal.title)", systemImage: "pencil.line")

                TextField("", text: $title, prompt: Text("عنوان، مثلاً: پروتئین بار").foregroundColor(Color.white.opacity(0.5)))
                    .font(GampetooFont.font(size: 14, weight: .regular))
                    .foregroundStyle(.white)
                    .focused($focus, equals: .title)
                    .padding(12)
                    .gampetooGlassChip(cornerRadius: 12)
                    .accessibilityLabel("عنوان")

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    field(.calories, "کالری", "کیلوکالری", $calories, placeholder: e.derivedCalories.map { QuickAddSupport.faNumber(Double($0)) } ?? "—")
                    field(.protein, "پروتئین", "گرم", $protein)
                    field(.carbs, "کربوهیدرات", "گرم", $carbs)
                    field(.fat, "چربی", "گرم", $fat)
                }

                if !e.enteredCalories, let d = e.derivedCalories {
                    Text("کالری از روی ماکروها حساب می‌شه: \(QuickAddSupport.faNumber(Double(d))) کیلوکالری")
                        .font(GampetooFont.font(size: 12, weight: .regular))
                        .foregroundStyle(Color.white.opacity(0.6))
                        .multilineTextAlignment(.center)
                }

                if e.anyInvalid {
                    Text("مقدارها باید عدد مثبت باشن.")
                        .font(GampetooFont.font(size: 12, weight: .regular))
                        .foregroundStyle(GampetooColors.avocadoYellow)
                }

                QAPrimaryButton(title: "افزودن به وعده", disabled: !e.valid) {
                    guard e.valid else { return }
                    qaDismissKeyboard()
                    onAdd(QuickAddSupport.makeManualEntry(title: title, macros: e))
                }
                QAGhostButton(title: "بستن", action: onClose)
            }
        }
        .frame(maxHeight: UIScreen.main.bounds.height * 0.85 - 100)
        .scrollDismissesKeyboard(.interactively)
    }

    private func field(_ f: Field, _ label: String, _ unit: String, _ text: Binding<String>, placeholder: String = "—") -> some View {
        VStack(spacing: 4) {
            (Text(label).foregroundColor(Color.white.opacity(0.7)) + Text(" (\(unit))").foregroundColor(Color.white.opacity(0.4)))
                .font(GampetooFont.font(size: 12, weight: .regular))
            TextField("", text: text, prompt: Text(placeholder).foregroundColor(Color.white.opacity(0.3)))
                .font(GampetooFont.font(size: 16, weight: .bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .keyboardType(.decimalPad)
                .focused($focus, equals: f)
                .submitLabel(.done)
                .onSubmit { qaDismissKeyboard() }
        }
        .frame(maxWidth: .infinity)
        .padding(12)
        .gampetooGlassChip(cornerRadius: 12)
        .contentShape(Rectangle())
        .onTapGesture { focus = f }
    }
}
