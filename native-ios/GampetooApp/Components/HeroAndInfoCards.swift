import SwiftUI
import GampetooCore

/// Port of `src/components/Header.tsx`:
/// `px-6 pt-8 pb-10 text-center` — "سلام {name}" (text-sm) over an h1 (text-3xl bold, mt-2).
public struct GampetooHeader: View {
    public let userName: String

    public var body: some View {
        VStack(spacing: 8) {
            Text("سلام \(userName)")
                .font(GampetooFont.font(size: 14))
                .foregroundStyle(.white)

            Text("امروز چه برنامه‌ای داری؟")
                .font(GampetooFont.font(size: 30, weight: .bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .padding(.top, 32)
        .padding(.bottom, 40)
    }
}

/// Port of `src/components/HeroCard.tsx`:
/// `glass-panel rounded-[32px] p-8 text-center`; icon 128pt at mt-6, h2 text-3xl bold mt-5, description text-sm leading-7 mt-4.
public struct GampetooHeroCard: View {
    public let title: String?
    public let emoji: String
    public let iconName: String?
    public let status: String
    public let description: String?
    public var onTap: (() -> Void)?

    public var body: some View {
        Button {
            if let onTap {
                GampetooHaptics.light()
                onTap()
            }
        } label: {
            VStack(spacing: 0) {
                if let title, !title.isEmpty {
                    Text(title)
                        .font(GampetooFont.font(size: 14))
                        .foregroundStyle(.white)
                }

                if let iconName {
                    BundleAssetImage(iconName, ext: "webp")
                        .scaledToFit()
                        .frame(width: 128, height: 128)
                        .padding(.top, 24)
                } else {
                    Text(emoji)
                        .font(.system(size: 60))
                        .padding(.top, 24)
                }

                Text(status)
                    .font(GampetooFont.font(size: 30, weight: .bold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(.top, 20)

                if let description, !description.isEmpty {
                    Text(description)
                        .font(GampetooFont.font(size: 14))
                        .lineSpacing(10)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding(.top, 16)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(32)
            .gampetooGlassPanel(cornerRadius: 32)
        }
        .buttonStyle(GampetooPressScaleStyle())
        .disabled(onTap == nil)
    }
}

/// Port of `src/components/InfoCard.tsx`:
/// `glass-panel rounded-3xl p-6 text-center`; icon text-3xl mb-4, title text-sm, value text-xl semibold mt-2.
public struct GampetooInfoCard: View {
    public let systemImage: String
    public let title: String
    public let value: String
    public var accentColor: Color = .white

    public var body: some View {
        VStack(spacing: 0) {
            Image(systemName: systemImage)
                .font(.system(size: 28, weight: .regular))
                .foregroundStyle(accentColor)
                .frame(height: 36)
                .padding(.bottom, 16)

            Text(title)
                .font(GampetooFont.font(size: 14))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)

            Text(value)
                .font(GampetooFont.font(size: 20, weight: .semibold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .padding(.top, 8)
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .gampetooGlassPanel(cornerRadius: 24)
    }
}
