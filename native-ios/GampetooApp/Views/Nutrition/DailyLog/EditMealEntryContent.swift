import SwiftUI
import GampetooCore

/// Body of `EditMealEntryModal.tsx` (put it inside `.gampetooModal`): the amount editor for one logged food.
///
/// Editable entries show a number field + unit + a live "X کالری · Y گرم پروتئین" preview (same rescale as
/// `DailyLogEngine.updateLoggedEntryQuantity`); older entries without a rescalable basis show a read-only note.
/// "حذف از این وعده" removes, "بستن" closes. lucide `Trash2` -> SF `trash`.
///
/// - Parameters:
///   - entry: the logged food being edited.
///   - onSave: valid quantity (> 0) to apply (Return in the field also saves).
///   - onRemove: delete the entry.
///   - onClose: dismiss.
public struct EditMealEntryContent: View {
    public let entry: LoggedFoodEntry
    public let onSave: (Double) -> Void
    public let onRemove: () -> Void
    public let onClose: () -> Void

    // Text, not a number: an emptied field must stay empty while retyped.
    @State private var value: String
    @FocusState private var focused: Bool

    public init(entry: LoggedFoodEntry, onSave: @escaping (Double) -> Void, onRemove: @escaping () -> Void, onClose: @escaping () -> Void) {
        self.entry = entry
        self.onSave = onSave
        self.onRemove = onRemove
        self.onClose = onClose
        let initial: String
        if let q = entry.quantity {
            initial = q == q.rounded() && abs(q) < 1e15 ? String(Int(q)) : String(q)
        } else {
            initial = ""
        }
        _value = State(initialValue: initial)
    }

    private var parsed: Double? { QuickAddSupport.parseLocalizedNumber(value) }
    private var valid: Bool { (parsed ?? 0) > 0 }

    public var body: some View {
        let editable = DailyLogSupport.isEntryEditable(entry)
        let preview = DailyLogSupport.previewMacros(entry: entry, quantity: parsed ?? 0, valid: valid)
        let previewText = "\(QuickAddSupport.faNumber(preview.calories)) کالری · \(QuickAddSupport.faNumber(preview.protein)) گرم پروتئین"

        VStack(spacing: 16) {
            Text(entry.name)
                .font(GampetooFont.font(size: 18, weight: .bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)

            if editable {
                HStack(spacing: 8) {
                    TextField("", text: $value)
                        .keyboardType(.decimalPad)
                        .focused($focused)
                        .multilineTextAlignment(.center)
                        .font(GampetooFont.font(size: 14, weight: .regular))
                        .foregroundStyle(.white)
                        .tint(.white)
                        .padding(8)
                        .frame(width: 80)
                        .gampetooGlassChip(cornerRadius: 8)
                        .onSubmit { if valid, let q = parsed { qaDismissKeyboard(); onSave(q) } }
                        .accessibilityLabel("مقدار")

                    Text(entry.unitLabel ?? "")
                        .font(GampetooFont.font(size: 14, weight: .regular))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Text(previewText)
                        .font(GampetooFont.font(size: 14, weight: .regular))
                        .foregroundStyle(Color.white.opacity(0.7))
                }
                .padding(12)
                .gampetooGlassChip(cornerRadius: 12)

                QAPrimaryButton(title: "ذخیره", disabled: !valid) {
                    qaDismissKeyboard()
                    onSave(parsed ?? 0)
                }
            } else {
                // Logged before the amount was recorded in a form that can be rescaled.
                VStack(spacing: 4) {
                    Text((entry.amount.map { "\($0) — " } ?? "") + previewText)
                        .font(GampetooFont.font(size: 14, weight: .regular))
                        .foregroundStyle(.white)
                    Text("مقدار این مورد قابل ویرایش نیست؛ برای تغییرش حذفش کن و دوباره اضافه کن.")
                        .font(GampetooFont.font(size: 12, weight: .regular))
                        .foregroundStyle(Color.white.opacity(0.6))
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(12)
                .gampetooGlassChip(cornerRadius: 12)
            }

            // `glass-tap` with no fill of its own: plain bold label + icon, press scale only.
            Button(action: onRemove) {
                HStack(spacing: 8) {
                    Image(systemName: "trash").font(.system(size: 18, weight: .regular))
                    Text("حذف از این وعده").font(GampetooFont.font(size: 16, weight: .bold))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(GampetooPressScaleStyle(scale: 0.974))

            QAGhostButton(title: "بستن", action: onClose)
        }
    }
}
