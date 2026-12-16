import SwiftUI
import GampetooCore

/// Port of `src/components/AuthIntroSlider.tsx`.
public struct AuthIntroSliderView: View {
    private static let slides: [(image: String, caption: String)] = [
        ("auth-slide-01", "هر روز صبح ببین امروز چه تمرینی داری و فردا چه خبره"),
        ("auth-slide-02", "کالری، وزن، فعالیت و آب روزانه‌ات یک‌جا و قابل پیگیری"),
        ("auth-slide-03", "غذاها رو دستی ثبت کن یا بگو چی خوردی تا هوش مصنوعی حسابش کنه"),
    ]

    @State private var index = 0
    @State private var direction: CGFloat = 1
    @State private var paused = false
    @State private var drag: CGFloat = 0

    public init() {}

    public var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Text(Self.slides[index].caption)
                    .font(GampetooFont.font(size: 16, weight: .bold))
                    .lineSpacing(3)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .id(index)
                    .transition(.asymmetric(
                        insertion: .opacity.animation(.linear(duration: 0.2).delay(0.2)),
                        removal: .opacity.animation(.linear(duration: 0.2))
                    ))
            }
            .frame(maxWidth: .infinity, minHeight: 56)

            Color.clear
                .frame(height: 256)
                .overlay(alignment: .top) {
                    ZStack(alignment: .top) {
                        BundleAssetImage(Self.slides[index].image)
                            .scaledToFit()
                            .frame(width: 224)
                            .fixedSize(horizontal: false, vertical: true)
                            .offset(x: drag)
                            .id(index)
                            .transition(.asymmetric(
                                insertion: .offset(x: direction * 60).combined(with: .opacity),
                                removal: .offset(x: direction * -60).combined(with: .opacity)
                            ))
                    }
                }
                .clipped()
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 8)
                        .onChanged { drag = $0.translation.width * 0.2 } // dragElastic 0.2
                        .onEnded { value in
                            let x = value.translation.width
                            withAnimation(Self.spring) { drag = 0 }
                            guard abs(x) >= 50 else { return }
                            paused = true
                            go(x > 0 ? 1 : -1)
                        }
                )
                // framer's x offsets and drag deltas are physical.
                .environment(\.layoutDirection, .leftToRight)
                .padding(.top, 16)

            HStack(spacing: 8) {
                ForEach(Self.slides.indices, id: \.self) { i in
                    Button {
                        paused = true
                        direction = i > index ? 1 : -1
                        withAnimation(Self.spring) { index = i }
                    } label: {
                        Capsule()
                            .fill(.white.opacity(i == index ? 1 : 0.3))
                            .frame(width: i == index ? 24 : 6, height: 6)
                            .contentShape(Rectangle().inset(by: -6))
                    }
                    .buttonStyle(.plain)
                    .animation(.easeInOut(duration: 0.3), value: index)
                    .accessibilityLabel("اسلاید \(i + 1)")
                }
            }
            .padding(.top, 16)
        }
        .padding(.horizontal, 20)
        .padding(.top, 24)
        .padding(.bottom, 20)
        .gampetooGlassPanel(cornerRadius: 24)
        .task(id: "\(index)-\(paused)") {
            guard !paused else { return }
            try? await Task.sleep(for: .milliseconds(4500))
            guard !Task.isCancelled else { return }
            go(1)
        }
    }

    // framer `{ type: "spring", stiffness: 260, damping: 30 }`
    private static let spring = Animation.interpolatingSpring(stiffness: 260, damping: 30)

    private func go(_ step: Int) {
        direction = CGFloat(step)
        // Let the new direction reach the outgoing view's removal transition before swapping.
        DispatchQueue.main.async {
            withAnimation(Self.spring) {
                index = (index + step + Self.slides.count) % Self.slides.count
            }
        }
    }
}
