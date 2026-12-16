import SwiftUI
import GampetooCore

/// Number/Hex helpers shared by the body & profile screens (web: `toFaDigits`, inline hex colors).
enum BodyFormat {
    static func faDigits(_ s: String) -> String { DateUtility.toPersianDigits(s) }

    /// JS `String(n)` (no trailing ".0") with Persian digits.
    static func fa(_ n: Double) -> String {
        let s = n == n.rounded() && abs(n) < 1e15 ? String(Int(n)) : String(n)
        return faDigits(s)
    }

    static func fa(_ n: Int) -> String { faDigits(String(n)) }
}

extension Color {
    /// `RRGGBB` hex (no `#`).
    init(bodyHex hex: String) {
        let v = UInt32(hex, radix: 16) ?? 0xFFFFFF
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}

/// `relative flex items-center justify-center` page header: centred title, glass-chip back circle on the
/// start (right, RTL) edge. SF Symbol `chevron.right` stands in for lucide `ChevronRight`.
struct BodyPageHeader: View {
    let title: String
    var titleSize: CGFloat = 18
    let onBack: () -> Void

    var body: some View {
        ZStack(alignment: .leading) {
            Text(title)
                .font(GampetooFont.font(size: titleSize, weight: .bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)

            Button(action: onBack) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .gampetooGlassChip(cornerRadius: 18)
                    .contentShape(Circle())
            }
            .buttonStyle(GampetooPressScaleStyle())
            .accessibilityLabel("بازگشت")
        }
    }
}

/// `.glass-selected` (white 22% + 1.5pt white 55% ring) as a background.
struct BodyGlassSelectedBackground: View {
    let cornerRadius: CGFloat
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).fill(Color.white.opacity(0.22))
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).strokeBorder(Color.white.opacity(0.55), lineWidth: 1.5)
        }
    }
}

/// A wheel with a configurable font size (the web month wheel uses `text-lg`; `GampetooWheelColumn` is fixed at 24).
/// Same geometry as `GampetooWheelColumn` / `WheelColumn.tsx`: 3 rows of 40pt, centre scaled 1.15, neighbours 0.65 @ 45%.
struct BodyWheelColumn: View {
    let values: [Int]
    @Binding var selection: Int
    var format: (Int) -> String
    var fontSize: CGFloat = 18
    var width: CGFloat

    @State private var scrolledID: Int?
    private let item: CGFloat = 40

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(spacing: 0) {
                ForEach(values, id: \.self) { value in
                    Text(format(value))
                        .font(GampetooFont.font(size: fontSize, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: item)
                        .visualEffect { content, proxy in
                            let mid = proxy.frame(in: .named("bodyWheel")).midY
                            let d = min(1, abs(mid - item * 3 / 2) / item)
                            return content.scaleEffect(1.15 - 0.5 * d).opacity(1 - 0.55 * d)
                        }
                        .id(value)
                }
            }
            .scrollTargetLayout()
        }
        .coordinateSpace(name: "bodyWheel")
        .contentMargins(.vertical, item, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $scrolledID, anchor: .center)
        .frame(width: width, height: item * 3)
        .overlay {
            Rectangle().fill(Color.clear).frame(height: item)
                .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.2)).frame(height: 1) }
                .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.2)).frame(height: 1) }
                .allowsHitTesting(false)
        }
        .onAppear { scrolledID = selection }
        .onChange(of: scrolledID) { _, new in
            guard let new, new != selection else { return }
            selection = new
            GampetooHaptics.selection()
        }
    }
}
