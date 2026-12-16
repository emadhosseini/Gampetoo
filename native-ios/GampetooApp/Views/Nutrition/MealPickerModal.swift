import SwiftUI
import GampetooCore

/// Port of `MealPickerModal.tsx` — "برای کدوم وعده ثبت کنم؟" 2-column grid of meal slots.
struct MealPickerContent: View {
    let options: [MealSlot]
    let onPick: (MealSlot) -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            QAHeading(text: "افزودن غذا")
            Text("برای کدوم وعده ثبت کنم؟")
                .font(GampetooFont.font(size: 14, weight: .regular))
                .foregroundStyle(Color.white.opacity(0.6))

            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(options) { option in
                        Button { onPick(option) } label: {
                            VStack(spacing: 8) {
                                Text(option.icon).font(.system(size: 24))
                                Text(option.title)
                                    .font(GampetooFont.font(size: 14, weight: .medium))
                                    .foregroundStyle(.white)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .gampetooGlassChip(cornerRadius: 16)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxHeight: 340)

            QAGhostButton(title: "بستن", action: onClose)
        }
    }
}
