import SwiftUI
import GampetooCore

/// Port of `src/components/WaterLogModal.tsx` ("ثبت آب"): stepper around a glass icon, save / close.
/// Logic mirrors `waterEngine.logGlasses` (adds to today's total, never negative).
struct WaterLogSheet: View {
    @Binding var isPresented: Bool
    let onLogged: () -> Void

    @Environment(GampetooStore.self) private var store
    @State private var glasses = WaterLogSheet.defaultGlasses

    private static let defaultGlasses = 1
    private static let maxGlasses = 20
    private static let water = Color(red: 0x38 / 255, green: 0xBD / 255, blue: 0xF8 / 255)

    init(isPresented: Binding<Bool>, onLogged: @escaping () -> Void) {
        self._isPresented = isPresented
        self.onLogged = onLogged
    }

    var body: some View {
        Color.clear
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .gampetooModal(isPresented: $isPresented, title: "ثبت آب") {
                VStack(spacing: 16) {
                    Text("چند لیوان آب خوردی؟")
                        .font(GampetooFont.font(size: 14, weight: .regular))
                        .foregroundStyle(.white.opacity(0.6))

                    HStack(spacing: 24) {
                        stepButton(systemName: "minus", label: "کم کردن") {
                            glasses = max(0, glasses - 1)
                        }
                        glassIcon
                        stepButton(systemName: "plus", label: "زیاد کردن") {
                            glasses = min(Self.maxGlasses, glasses + 1)
                        }
                    }

                    Button(action: save) {
                        Text("ثبت")
                            .font(GampetooFont.font(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .gampetooGlassAction(cornerRadius: 16)
                    }
                    .buttonStyle(GampetooPressScaleStyle())
                    .disabled(glasses <= 0)
                    .opacity(glasses <= 0 ? 0.4 : 1)

                    Button {
                        GampetooHaptics.light()
                        isPresented = false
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
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(GampetooPressScaleStyle())
                }
                .multilineTextAlignment(.center)
            }
    }

    private func save() {
        guard glasses > 0 else { return }
        GampetooHaptics.success()
        store.logGlasses(glasses)
        onLogged()
        isPresented = false
    }

    private func stepButton(systemName: String, label: String, action: @escaping () -> Void) -> some View {
        Button {
            GampetooHaptics.selection()
            action()
        } label: {
            Image(systemName: systemName)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .gampetooGlassChip(cornerRadius: 22)
        }
        .buttonStyle(GampetooPressScaleStyle())
        .accessibilityLabel(label)
    }

    /// Trapezoid glass (viewBox 100x100), always full; the count sits over it.
    private var glassIcon: some View {
        ZStack {
            GlassShape()
                .fill(Self.water.opacity(0.25))
            GlassShape()
                .stroke(.white.opacity(0.55), style: StrokeStyle(lineWidth: 3.5 * 112 / 100, lineJoin: .round))
            Path { p in
                p.move(to: CGPoint(x: 28, y: 16))
                p.addLine(to: CGPoint(x: 72, y: 16))
            }
            .applying(CGAffineTransform(scaleX: 1.12, y: 1.12))
            .stroke(.white, style: StrokeStyle(lineWidth: 4 * 1.12, lineCap: .round))

            Text(Self.faDigits(glasses))
                .font(GampetooFont.font(size: 30, weight: .bold))
                .foregroundStyle(.white)
                .offset(y: 12)
        }
        .frame(width: 112, height: 112)
        .environment(\.layoutDirection, .rightToLeft)
    }

    private static func faDigits(_ n: Int) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "fa_IR")
        f.numberStyle = .none
        return f.string(from: NSNumber(value: n)) ?? String(n)
    }
}

private struct GlassShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 100
        var p = Path()
        p.move(to: CGPoint(x: 35 * s, y: 84 * s))
        p.addLine(to: CGPoint(x: 65 * s, y: 84 * s))
        p.addLine(to: CGPoint(x: 72 * s, y: 16 * s))
        p.addLine(to: CGPoint(x: 28 * s, y: 16 * s))
        p.closeSubpath()
        return p
    }
}
