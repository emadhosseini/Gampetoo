import SwiftUI
import GampetooCore

/// Port of `PlanTextImportModal`: "نوشتن برنامه با متن" — a day of eating pasted as text is read on-device
/// (AI only for lines the catalog can't resolve), reviewed, then written onto the chosen plan.
///
/// This is the modal CARD CONTENT (heading, fields, buttons); present it with `.gampetooModal(isPresented:)`
/// (as `NutritionPlanDetailView` does) so it gets the standard overlay card (24pt padding, glass surface).
/// Requires `GampetooStore` in the environment. State is fresh each time the content is (re)presented.
public struct PlanTextImportSheet: View {
    @Environment(GampetooStore.self) private var store

    private let planType: MealPlanType
    private let onClose: () -> Void
    private let onApplied: () -> Void

    /// - Parameters:
    ///   - planType: which of the two plans the text is written onto.
    ///   - onClose: close/dismiss ("بستن", and after a successful write).
    ///   - onApplied: fired after the plan was actually written to the program.
    public init(planType: MealPlanType, onClose: @escaping () -> Void, onApplied: @escaping () -> Void) {
        self.planType = planType
        self.onClose = onClose
        self.onApplied = onApplied
    }

    private enum Step { case input, loading, review(usedAi: Bool, aiError: String?), error(String) }

    private static let placeholder = """
    صبحانه: ۳ عدد تخم‌مرغ کامل
    میان‌وعده صبح: ۱۵۰ گرم ماست پروتئینی
    ناهار: ۱۹۳ گرم سیب‌زمینی تنوری + ۱۵۰ گرم سینه مرغ
    شام: ۲۰۰ گرم ماهی
    """

    @State private var text = ""
    @State private var meals: [ImportedMeal] = []
    @State private var skipped: Set<Int> = []
    @State private var step: Step = .input
    @State private var pasteFailed = false

    private var username: String { store.currentUsername ?? "" }
    private var slots: [MealSlot] { SeedDataLoader.shared.mealSlots }
    private var planTitle: String { planType == .workout ? "برنامه‌ی روز تمرین" : "برنامه‌ی روز استراحت" }

    private var writable: [ImportedMeal] {
        meals.enumerated().filter { $0.element.slotId != nil && !$0.element.items.isEmpty && !skipped.contains($0.offset) }.map(\.element)
    }
    private var unrouted: [ImportedMeal] {
        meals.enumerated().filter { $0.element.slotId == nil && !$0.element.items.isEmpty && !skipped.contains($0.offset) }.map(\.element)
    }

    public var body: some View {
        VStack(spacing: 16) {
            Text("نوشتن برنامه با متن")
                .font(GampetooFont.font(size: 18, weight: .bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)

            Text("روی \(planTitle) نوشته می‌شه")
                .font(GampetooFont.font(size: 12, weight: .regular))
                .foregroundStyle(Color.white.opacity(0.5))
                .multilineTextAlignment(.center)

            switch step {
            case .input: inputBody
            case .loading: loadingBody
            case .error(let message): errorBody(message)
            case .review(_, let aiError): reviewBody(aiError)
            }

            QAGhostButton(title: "بستن", action: onClose)
        }
        .multilineTextAlignment(.center)
    }

    // MARK: Input

    private var inputBody: some View {
        VStack(spacing: 16) {
            TextEditor(text: $text)
                .scrollContentBackground(.hidden)
                .font(GampetooFont.font(size: 14, weight: .regular))
                .foregroundStyle(.white)
                .lineSpacing(8)
                .multilineTextAlignment(.leading)
                .frame(height: 8 * 28)
                .padding(12)
                .gampetooGlassChip(cornerRadius: 12)
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text(Self.placeholder)
                            .font(GampetooFont.font(size: 14, weight: .regular))
                            .lineSpacing(8)
                            .foregroundStyle(Color.white.opacity(0.35))
                            .multilineTextAlignment(.leading)
                            .padding(.horizontal, 17).padding(.vertical, 20)
                            .allowsHitTesting(false)
                    }
                }

            Button(action: handlePaste) {
                HStack(spacing: 6) {
                    Image(systemName: "doc.on.clipboard").font(.system(size: 13, weight: .regular))
                    Text("جایگذاری از کلیپ‌بورد").font(GampetooFont.font(size: 12, weight: .semibold))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .gampetooGlassChip(cornerRadius: 12)
            }
            .buttonStyle(GampetooPressScaleStyle(scale: 0.955))

            if pasteFailed {
                Text("دسترسی به کلیپ‌بورد ممکن نشد — روی کادر بالا نگه دار و از منوی خود گوشی «Paste» رو بزن.")
                    .font(GampetooFont.font(size: 11, weight: .regular))
                    .foregroundStyle(PlanEditorColors.amber300)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Text("فقط وعده‌هایی که توی متن نوشتی جایگزین می‌شن؛ بقیه دست‌نخورده می‌مونن.")
                .font(GampetooFont.font(size: 12, weight: .regular))
                .foregroundStyle(Color.white.opacity(0.5))
                .lineSpacing(7)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)

            QAPrimaryButton(title: "خواندن متن", disabled: text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
                Task { await handleRead() }
            }
        }
    }

    private var loadingBody: some View {
        VStack(spacing: 12) {
            PlanWaitingDots()
            Text("در حال خواندن متن...")
                .font(GampetooFont.font(size: 14, weight: .regular))
                .foregroundStyle(Color.white.opacity(0.6))
        }
        .padding(.vertical, 32)
    }

    private func errorBody(_ message: String) -> some View {
        VStack(spacing: 16) {
            Text(message)
                .font(GampetooFont.font(size: 14, weight: .regular))
                .foregroundStyle(PlanEditorColors.red300)
                .multilineTextAlignment(.center)
                .padding(12)
                .frame(maxWidth: .infinity)
                .background(Color.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            QAPrimaryButton(title: "دوباره") { step = .input }
        }
    }

    // MARK: Review

    private func reviewBody(_ aiError: String?) -> some View {
        VStack(spacing: 16) {
            if let aiError {
                Text("بعضی خط‌ها نیاز به هوش مصنوعی داشتن و ازش جواب نگرفتیم: \(aiError)")
                    .font(GampetooFont.font(size: 12, weight: .regular))
                    .foregroundStyle(PlanEditorColors.amber300)
                    .multilineTextAlignment(.center)
                    .padding(12)
                    .frame(maxWidth: .infinity)
                    .background(PlanEditorColors.amber500.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            ForEach(Array(meals.enumerated()), id: \.offset) { index, meal in
                mealGroup(index: index, meal: meal)
            }

            if !unrouted.isEmpty {
                Text("\(QuickAddSupport.faNumber(Double(unrouted.count))) وعده هنوز انتخاب نشده: \(unrouted.map { "«\($0.label)»" }.joined(separator: "، "))")
                    .font(GampetooFont.font(size: 12, weight: .regular))
                    .foregroundStyle(PlanEditorColors.amber300)
                    .multilineTextAlignment(.center)
                    .padding(12)
                    .frame(maxWidth: .infinity)
                    .background(PlanEditorColors.amber500.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            QAPrimaryButton(title: "نوشتن روی برنامه", disabled: writable.isEmpty || !unrouted.isEmpty, action: handleApply)
        }
    }

    private func mealGroup(index: Int, meal: ImportedMeal) -> some View {
        let isSkipped = skipped.contains(index)
        let needsRouting = meal.slotId == nil && !isSkipped
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)

        let controls = HStack(spacing: 8) {
            PlanMenuChip(
                items: [(value: "", title: "انتخاب وعده...")] + slots.map { (value: $0.id, title: $0.title) },
                selection: meal.slotId ?? "", placeholder: "انتخاب وعده...",
                fontSize: 12, tinted: needsRouting
            ) { slotId in
                meals[index].slotId = slotId.isEmpty ? nil : slotId
            }

            Button {
                if skipped.contains(index) { skipped.remove(index) } else { skipped.insert(index) }
            } label: {
                Text(isSkipped ? "برگردون" : "نادیده بگیر")
                    .font(GampetooFont.font(size: 11, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.7))
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .gampetooGlassChip(cornerRadius: 8)
            }
            .buttonStyle(GampetooPressScaleStyle(scale: 0.955))
        }

        let label = Text(meal.label)
            .font(GampetooFont.font(size: 14, weight: .bold))
            .foregroundStyle(.white)

        return VStack(spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { label; Spacer(minLength: 8); controls }
                VStack(alignment: .leading, spacing: 8) { label; controls }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if needsRouting {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle").font(.system(size: 11))
                    Text("این عنوان شناخته نشد — وعده‌اش رو انتخاب کن، وگرنه نوشته نمی‌شه.")
                        .font(GampetooFont.font(size: 11, weight: .regular))
                        .multilineTextAlignment(.leading)
                }
                .foregroundStyle(PlanEditorColors.amber300)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            ForEach(meal.items) { item in
                itemCard(mealIndex: index, item: item)
            }

            if !meal.unresolved.isEmpty {
                Text("شناخته نشد: \(meal.unresolved.joined(separator: "، "))")
                    .font(GampetooFont.font(size: 11, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.5))
                    .multilineTextAlignment(.leading)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .padding(needsRouting ? 12 : 0)
        .background {
            if needsRouting {
                shape.fill(PlanEditorColors.amber500.opacity(0.05))
                shape.strokeBorder(PlanEditorColors.amber400.opacity(0.40), lineWidth: 1)
            }
        }
        .opacity(isSkipped ? 0.4 : 1)
    }

    private func itemCard(mealIndex: Int, item: ImportedFood) -> some View {
        let macros = PlanTextImport.itemMacros(item)
        return VStack(spacing: 8) {
            HStack(spacing: 8) {
                Text(item.food.nameFa)
                    .font(GampetooFont.font(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if item.estimated {
                    HStack(spacing: 4) {
                        Image(systemName: "sparkles").font(.system(size: 10))
                        Text("تخمینی").font(GampetooFont.font(size: 10, weight: .regular))
                    }
                    .foregroundStyle(PlanEditorColors.amber300)
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(PlanEditorColors.amber500.opacity(0.15), in: Capsule())
                }

                Button { removeItem(mealIndex: mealIndex, key: item.key) } label: {
                    Image(systemName: "trash").font(.system(size: 13)).foregroundStyle(Color.white.opacity(0.4))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("حذف \(item.food.nameFa)")
            }

            HStack(spacing: 8) {
                PlanDecimalField(value: item.quantity) { q in updateItem(mealIndex: mealIndex, key: item.key, quantity: q) }

                PlanMenuChip(
                    items: item.food.servingUnits.map { (value: $0.label, title: $0.label) },
                    selection: item.unit.label, placeholder: item.unit.label, fillWidth: true
                ) { label in updateItem(mealIndex: mealIndex, key: item.key, unitLabel: label) }
                .accessibilityLabel("واحد")

                Text("\(QuickAddSupport.faNumber(Double(macros.calories))) کالری")
                    .font(GampetooFont.font(size: 12, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.6))
                    .lineLimit(1)
                    .fixedSize()
            }

            // What the line said, so a wrong match is obvious before it's written.
            Text("«\(item.raw)»")
                .font(GampetooFont.font(size: 10, weight: .regular))
                .foregroundStyle(Color.white.opacity(0.35))
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .gampetooGlassChip(cornerRadius: 12)
    }

    // MARK: Actions

    private func handlePaste() {
        if let clip = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines), !clip.isEmpty {
            let prev = text.trimmingCharacters(in: .whitespacesAndNewlines)
            text = prev.isEmpty ? clip : "\(prev)\n\(clip)"
            pasteFailed = false
        } else {
            pasteFailed = true
        }
    }

    private func handleRead() async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        qaDismissKeyboard()
        step = .loading

        let engine = store.nutritionEngine
        let pool = engine.quickAddRegularFoods(username: username) + engine.quickAddSupplementFoods()
        let supabase = store.supabase
        let result = await PlanTextImport.importDayText(trimmed, slots: slots, pool: pool) { text in
            try await supabase.parseMealWithAI(text: text)
        }

        let total = result.meals.reduce(0) { $0 + $1.items.count }
        if total == 0 {
            step = .error(result.aiError ?? "چیزی از متن خونده نشد. هر خط رو به شکل «صبحانه: ۲ عدد تخم مرغ» بنویس.")
            return
        }
        meals = result.meals
        skipped = []
        step = .review(usedAi: result.usedAi, aiError: result.aiError)
    }

    private func updateItem(mealIndex: Int, key: String, quantity: Double? = nil, unitLabel: String? = nil) {
        guard meals.indices.contains(mealIndex),
              let i = meals[mealIndex].items.firstIndex(where: { $0.key == key }) else { return }
        if let quantity { meals[mealIndex].items[i].quantity = quantity }
        if let unitLabel {
            meals[mealIndex].items[i].unit = PlanTextImport.unitFor(food: meals[mealIndex].items[i].food, label: unitLabel)
        }
    }

    private func removeItem(mealIndex: Int, key: String) {
        guard meals.indices.contains(mealIndex) else { return }
        meals[mealIndex].items.removeAll { $0.key == key }
    }

    private func handleApply() {
        guard unrouted.isEmpty else { return }
        var program = store.programEngine.getActiveProgram(username: username)
        let existing = planType == .workout ? program.nutrition.workout : program.nutrition.rest
        let next = PlanTextImport.apply(writable, to: existing, slots: slots)
        if planType == .workout { program.nutrition.workout = next } else { program.nutrition.rest = next }
        store.programEngine.updateProgram(program, username: username, trackAsUserEdit: true)
        onApplied()
        onClose()
    }
}
