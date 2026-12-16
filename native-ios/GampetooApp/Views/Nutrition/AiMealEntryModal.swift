import SwiftUI
import GampetooCore

/// Port of `AiMealEntryModal.tsx`: describe -> parse-meal edge function -> match local DB -> confirm -> log.
struct AiMealEntryContent: View {
    @Environment(GampetooStore.self) private var store

    let meal: MealSlot
    var dateISO: String = DateUtility.todayLocalISO()
    let onClose: () -> Void

    private enum Screen {
        case input, loading
        case results(matched: [MatchedAIMealItem], unmatched: [ParsedAIMealItem])
        case error(String)
    }

    @State private var description = ""
    @State private var screen: Screen = .input
    @FocusState private var focused: Bool

    private var username: String { store.currentUsername ?? "" }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                QAHeading(text: "افزودن با هوش مصنوعی به وعده \(meal.title)", systemImage: "sparkles")

                switch screen {
                case .input, .loading:
                    inputBody
                case .error(let message):
                    Text(message)
                        .font(GampetooFont.font(size: 14, weight: .regular))
                        .foregroundStyle(GampetooColors.avocadoYellow)
                        .multilineTextAlignment(.center)
                    QAPrimaryButton(title: "تلاش دوباره") { screen = .input }
                case .results(let matched, let unmatched):
                    resultsBody(matched, unmatched)
                }

                if case .results = screen {} else {
                    QAGhostButton(title: "بستن", action: onClose)
                }
            }
        }
        .frame(maxHeight: UIScreen.main.bounds.height * 0.85 - 100)
        .scrollDismissesKeyboard(.interactively)
    }

    private var isLoading: Bool { if case .loading = screen { return true } else { return false } }

    private var inputBody: some View {
        VStack(spacing: 16) {
            TextEditor(text: $description)
                .scrollContentBackground(.hidden)
                .font(GampetooFont.font(size: 14, weight: .regular))
                .foregroundStyle(.white)
                .focused($focused)
                .frame(height: 100)
                .padding(8)
                .gampetooGlassChip(cornerRadius: 12)
                .opacity(isLoading ? 0.6 : 1)
                .disabled(isLoading)
                .overlay(alignment: .topLeading) {
                    if description.isEmpty {
                        Text("مثلاً: یک بشقاب چلوکباب با یک لیوان دوغ")
                            .font(GampetooFont.font(size: 14, weight: .regular))
                            .foregroundStyle(Color.white.opacity(0.5))
                            .padding(.horizontal, 13).padding(.vertical, 16)
                            .allowsHitTesting(false)
                    }
                }

            QAPrimaryButton(
                title: isLoading ? "..." : "محاسبه",
                disabled: description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isLoading
            ) { Task { await calculate() } }
        }
    }

    private func resultsBody(_ matched: [MatchedAIMealItem], _ unmatched: [ParsedAIMealItem]) -> some View {
        let totalCal = matched.reduce(0) { $0 + $1.macros.calories }
        let totalPro = matched.reduce(0) { $0 + $1.macros.protein }
        return VStack(spacing: 12) {
            VStack(spacing: 8) {
                ForEach(Array(matched.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .top, spacing: 6) {
                        HStack(spacing: 4) {
                            Text(item.food.nameFa).font(GampetooFont.font(size: 14, weight: .medium)).foregroundStyle(.white)
                            Text("(\(QuickAddSupport.faNumber(item.quantity)) \(item.unit.label))")
                                .font(GampetooFont.font(size: 14, weight: .regular)).foregroundStyle(Color.white.opacity(0.6))
                            if item.estimated {
                                Text("تخمینی")
                                    .font(GampetooFont.font(size: 10, weight: .regular))
                                    .foregroundStyle(GampetooColors.avocadoYellow)
                                    .padding(.horizontal, 8).padding(.vertical, 2)
                                    .gampetooGlassChip(cornerRadius: 10)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Text("\(QuickAddSupport.faNumber(Double(item.macros.calories))) کالری · \(QuickAddSupport.faNumber(Double(item.macros.protein))) گرم پروتئین")
                            .font(GampetooFont.font(size: 12, weight: .regular))
                            .foregroundStyle(Color.white.opacity(0.7))
                    }
                    .padding(12)
                    .gampetooGlassChip(cornerRadius: 12)
                }
            }

            if !unmatched.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("این موارد پیدا نشدن و اضافه نمی‌شن:")
                        .font(GampetooFont.font(size: 12, weight: .regular)).foregroundStyle(Color.white.opacity(0.6))
                    ForEach(Array(unmatched.enumerated()), id: \.offset) { _, u in
                        Text(u.name).font(GampetooFont.font(size: 12, weight: .regular)).foregroundStyle(Color.white.opacity(0.5))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.2), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
            }

            Text("جمع کالری: \(QuickAddSupport.faNumber(Double(totalCal))) · جمع پروتئین: \(QuickAddSupport.faNumber(Double(totalPro))) گرم")
                .font(GampetooFont.font(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)

            QAPrimaryButton(title: "افزودن به وعده") { confirm(matched) }
            QAGhostButton(title: "بازگشت") { screen = .input }
        }
    }

    private func calculate() async {
        let trimmed = description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        qaDismissKeyboard()
        screen = .loading
        do {
            let parsed = try await store.supabase.parseMealWithAI(text: trimmed)
            let result = store.nutritionEngine.matchAIItems(parsed, username: username)
            if result.matched.isEmpty {
                screen = .error("هیچ‌کدوم از خوراکی‌هایی که نوشتی توی دیتابیس پیدا نشد.")
            } else {
                screen = .results(matched: result.matched, unmatched: result.unmatched)
            }
        } catch {
            let msg = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            screen = .error(msg.isEmpty ? "خطایی پیش اومد." : msg)
        }
    }

    private func confirm(_ matched: [MatchedAIMealItem]) {
        for item in matched {
            store.nutritionEngine.addLoggedFood(
                QuickAddSupport.makeEntry(food: item.food, unit: item.unit, quantity: item.quantity, macros: item.macros),
                mealId: meal.id, dateISO: dateISO, username: username)
        }
        GampetooHaptics.success()
        onClose()
    }
}
