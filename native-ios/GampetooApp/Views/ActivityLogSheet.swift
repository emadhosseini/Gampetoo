import SwiftUI
import GampetooCore

/// Port of `src/components/progress/ActivityLogModal.tsx`.
/// Defaults to today; pass `date` to log against a browsed day (ActivityTabRoot flow).
struct ActivityLogSheet: View {
    @Binding var isPresented: Bool
    var date: String? = nil
    var onLogged: () -> Void

    @Environment(GampetooStore.self) private var store

    private static let step = 10
    private static let defaultCalories = 200

    @State private var calories = ActivityLogSheet.defaultCalories
    @State private var draft = String(ActivityLogSheet.defaultCalories)
    @State private var note = ""
    @FocusState private var amountFocused: Bool

    init(isPresented: Binding<Bool>, date: String? = nil, onLogged: @escaping () -> Void) {
        self._isPresented = isPresented
        self.date = date
        self.onLogged = onLogged
    }

    var body: some View {
        Color.clear
            .gampetooModal(isPresented: $isPresented) { card }
            .allowsHitTesting(isPresented)
    }

    private var card: some View {
        VStack(spacing: 16) {
            Text("ثبت فعالیت")
                .font(GampetooFont.font(size: 18, weight: .bold))
                .foregroundStyle(.white)

            Text("چند کالری سوزوندی؟")
                .font(GampetooFont.font(size: 14))
                .foregroundStyle(.white.opacity(0.6))

            HStack {
                stepButton(system: "minus", label: "کم کردن") { setCalories(max(0, calories - Self.step)) }
                Spacer(minLength: 0)
                TextField("", text: $draft)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.center)
                    .font(GampetooFont.font(size: 24, weight: .bold))
                    .foregroundStyle(.white)
                    .tint(.white)
                    .frame(width: 80)
                    .focused($amountFocused)
                    .onChange(of: draft) { _, new in
                        guard amountFocused else { return }
                        let parsed = Self.parseNumber(new)
                        calories = max(0, Int(parsed ?? 0))
                    }
                    .onChange(of: amountFocused) { _, focused in
                        if focused {
                            // `onFocus => select()` — the whole figure is replaced on first keystroke.
                            DispatchQueue.main.async {
                                UIApplication.shared.sendAction(#selector(UIResponder.selectAll(_:)), to: nil, from: nil, for: nil)
                            }
                        } else {
                            draft = String(calories)
                        }
                    }
                    .toolbar {
                        ToolbarItemGroup(placement: .keyboard) {
                            Spacer()
                            Button("تمام") { amountFocused = false }
                        }
                    }
                Spacer(minLength: 0)
                stepButton(system: "plus", label: "زیاد کردن") { setCalories(calories + Self.step) }
            }
            .padding(12)
            .gampetooSelectorPill(cornerRadius: 12)

            Text("\(Self.faDigits(calories)) کالری")
                .font(GampetooFont.font(size: 12))
                .foregroundStyle(.white.opacity(0.5))

            noteField

            Button {
                save()
            } label: {
                Text("ثبت")
                    .font(GampetooFont.font(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .gampetooGlassAction(cornerRadius: 16)
            }
            .buttonStyle(GampetooPressScaleStyle(scale: 0.98))
            .disabled(calories <= 0)
            .opacity(calories <= 0 ? 0.4 : 1)

            Button {
                close()
            } label: {
                Text("بستن")
                    .font(GampetooFont.font(size: 16, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(.white.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(GampetooPressScaleStyle(scale: 0.98))
        }
        .multilineTextAlignment(.center)
    }

    private var noteField: some View {
        TextField(
            "",
            text: $note,
            prompt: Text("چه فعالیتی بود؟ (اختیاری) — مثلاً دوچرخه‌سواری ۳۰ دقیقه")
                .foregroundColor(.white.opacity(0.4)),
            axis: .vertical
        )
        .lineLimit(3...3)
        .font(GampetooFont.font(size: 14))
        .foregroundStyle(.white)
        .tint(.white)
        .multilineTextAlignment(.leading) // RTL root: leading == right (text-right)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .gampetooGlassChip(cornerRadius: 12)
    }

    private func stepButton(system: String, label: String, action: @escaping () -> Void) -> some View {
        Button {
            GampetooHaptics.light()
            action()
        } label: {
            Image(systemName: system)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(GampetooPressScaleStyle())
        .accessibilityLabel(label)
    }

    private func setCalories(_ value: Int) {
        calories = value
        draft = String(value)
    }

    private func close() {
        amountFocused = false
        isPresented = false
    }

    private func save() {
        guard calories > 0, let username = store.currentUsername else { return }
        amountFocused = false
        let engine = ActivityLogEngine(store: store.kvStore)
        engine.logActivityEntry(
            calories: Double(calories), note: note, username: username,
            date: date ?? DateUtility.todayLocalISO()
        )
        GampetooHaptics.success()
        store.notifyMutation(baseKey: SyncKeys.activityLog)
        store.notifyMutation(baseKey: SyncKeys.activityLogEntries)
        note = ""
        isPresented = false
        onLogged()
    }

    // MARK: - Digits

    static func faDigits(_ value: Int) -> String {
        let fa = Array("۰۱۲۳۴۵۶۷۸۹")
        return String(String(value).map { c in c.wholeNumberValue.map { fa[$0] } ?? c })
    }

    /// Persian/Arabic digits + `٫`/`,` separators → number (mirrors `parseLocalizedNumber`).
    static func parseNumber(_ raw: String) -> Double? {
        var out = ""
        for c in raw.trimmingCharacters(in: .whitespaces) {
            if let scalar = c.unicodeScalars.first {
                switch scalar.value {
                case 0x06F0...0x06F9: out.append(Character(String(scalar.value - 0x06F0)))
                case 0x0660...0x0669: out.append(Character(String(scalar.value - 0x0660)))
                case 0x066B, 0x066C, 0x002C: out.append(".")
                default: out.append(c)
                }
            }
        }
        guard !out.isEmpty, out != ".", let n = Double(out), n.isFinite, n >= 0 else { return nil }
        return n
    }
}
