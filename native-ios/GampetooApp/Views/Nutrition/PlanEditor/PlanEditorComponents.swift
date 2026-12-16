import SwiftUI
import GampetooCore

/// Shared building blocks of the nutrition-plan settings pages (web: `NutritionPlanLibraryPage`,
/// `NutritionPlanDetailPage`, `PlanTextImportModal`).

enum PlanEditorColors {
    /// Tailwind zinc-200 (chevrons).
    static let zinc200 = Color(red: 228 / 255, green: 228 / 255, blue: 231 / 255)
    /// amber-300 / amber-400 / amber-500, red-300.
    static let amber300 = Color(red: 252 / 255, green: 211 / 255, blue: 77 / 255)
    static let amber400 = Color(red: 251 / 255, green: 191 / 255, blue: 36 / 255)
    static let amber500 = Color(red: 245 / 255, green: 158 / 255, blue: 11 / 255)
    static let red300 = Color(red: 252 / 255, green: 165 / 255, blue: 165 / 255)
}

/// Page header: centred title with the glass back chip (`h-9 w-9`, ChevronRight) pinned to the
/// physical right edge (`absolute right-0`).
struct PlanPageHeader: View {
    let title: String
    let titleSize: CGFloat
    var titleHorizontalPadding: CGFloat = 0
    let onBack: () -> Void

    var body: some View {
        ZStack {
            Text(title)
                .font(GampetooFont.font(size: titleSize, weight: .bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .padding(.horizontal, titleHorizontalPadding)
                .frame(maxWidth: .infinity)

            HStack {
                Spacer()
                Button(action: onBack) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .gampetooGlassChip(cornerRadius: 18)
                        .contentShape(Circle())
                }
                .buttonStyle(GampetooPressScaleStyle(scale: 0.955))
                .accessibilityLabel("بازگشت")
            }
            .environment(\.layoutDirection, .leftToRight)
        }
        .frame(minHeight: 36)
    }
}

/// `w-full glass-action rounded-2xl py-4 text-lg font-bold` (page save buttons).
struct PlanSaveButton: View {
    let saved: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(saved ? "ذخیره شد ✅" : "ذخیره")
                .font(GampetooFont.font(size: 18, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .gampetooGlassAction(cornerRadius: 16)
        }
        .buttonStyle(GampetooPressScaleStyle())
    }
}

/// Port of `DecimalNumberInput`: string draft while focused (so "1." / clearing never snaps to 0),
/// Persian digits and `٫` accepted, commits on every parsable edit and on blur.
struct PlanDecimalField: View {
    let value: Double
    let onChange: (Double) -> Void
    var accessibilityLabel: String = "مقدار"
    var width: CGFloat = 64
    var fontSize: CGFloat = 14

    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("", text: Binding(
            get: { focused ? draft : PlanEditing.jsNumber(value) },
            set: { text in
                draft = text
                if let parsed = QuickAddSupport.parseLocalizedNumber(text) {
                    onChange(parsed)
                } else if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    onChange(0)
                }
            }))
            .font(GampetooFont.font(size: fontSize, weight: .regular))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .keyboardType(.decimalPad)
            .focused($focused)
            .frame(width: width - 16)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .gampetooGlassChip(cornerRadius: 8)
            .accessibilityLabel(accessibilityLabel)
            .onChange(of: focused) { _, isFocused in
                if isFocused {
                    draft = PlanEditing.jsNumber(value)
                } else if let parsed = QuickAddSupport.parseLocalizedNumber(draft) {
                    onChange(parsed)
                    draft = PlanEditing.jsNumber(parsed)
                } else {
                    draft = PlanEditing.jsNumber(value)
                }
            }
    }
}

/// Native-`<select>` stand-in: a glass chip showing the current title with the up/down chevron.
struct PlanMenuChip<Item: Hashable>: View {
    let items: [(value: Item, title: String)]
    let selection: Item?
    let placeholder: String
    var fontSize: CGFloat = 14
    var cornerRadius: CGFloat = 8
    var tinted = false
    var fillWidth = false
    let onSelect: (Item) -> Void

    private var currentTitle: String {
        items.first(where: { $0.value == selection })?.title ?? placeholder
    }

    var body: some View {
        Menu {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                Button(item.title) { onSelect(item.value) }
            }
        } label: {
            HStack(spacing: 6) {
                Text(currentTitle)
                    .font(GampetooFont.font(size: fontSize, weight: .regular))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if fillWidth { Spacer(minLength: 0) }
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.6))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .frame(maxWidth: fillWidth ? .infinity : nil)
            .background {
                if tinted {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).fill(PlanEditorColors.amber500.opacity(0.20))
                } else {
                    Color.clear.gampetooGlassChip(cornerRadius: cornerRadius)
                }
            }
        }
    }
}

/// `WaitingDots`: "منتظر باش" with 0-3 dots building up every 400 ms.
struct PlanWaitingDots: View {
    var label = "منتظر باش"

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.4)) { context in
            let count = Int(context.date.timeIntervalSinceReferenceDate / 0.4) % 4
            Text("\(label) \(String(repeating: ".", count: count))")
                .font(GampetooFont.font(size: 16, weight: .regular))
                .foregroundStyle(.white)
        }
    }
}
