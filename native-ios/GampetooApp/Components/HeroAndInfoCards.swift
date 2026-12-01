import SwiftUI
import GampetooCore

/// Exact match to `src/components/Header.tsx` + SideMenu avatar trigger.
public struct GampetooHeader: View {
    public let userName: String
    public let gender: Gender?
    public let isSyncing: Bool
    public let onMenuTap: () -> Void

    public var body: some View {
        ZStack(alignment: .topLeading) {
            VStack(spacing: 8) {
                Text(userName.isEmpty ? "سلام" : "سلام \(userName)")
                    .font(GampetooFont.font(size: 14, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.92))

                Text("امروز چه برنامه‌ای داری؟")
                    .font(GampetooFont.font(size: 28, weight: .bold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 24)
            .padding(.bottom, 28)

            Button {
                GampetooHaptics.light()
                onMenuTap()
            } label: {
                ZStack {
                    BundleAssetImage(CharacterIcons.avatarIconName(gender: gender), ext: "webp")
                        .scaledToFit()
                        .frame(width: 34, height: 34)
                        .clipShape(Circle())
                    if isSyncing {
                        ProgressView()
                            .tint(GampetooColors.avocadoYellow)
                            .scaleEffect(0.7)
                    }
                }
                .frame(width: 42, height: 42)
                .gampetooGlassChip(cornerRadius: 21)
            }
            .buttonStyle(.plain)
            .padding(.top, 12)
        }
        .padding(.horizontal, 20)
    }
}

/// Exact match to `src/components/HeroCard.tsx`.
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
                        .font(GampetooFont.font(size: 14, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.92))
                }

                if let iconName {
                    BundleAssetImage(iconName, ext: "webp")
                        .scaledToFit()
                        .frame(width: 128, height: 128)
                        .padding(.top, 22)
                } else {
                    Text(emoji)
                        .font(.system(size: 56))
                        .padding(.top, 22)
                }

                Text(status)
                    .font(GampetooFont.font(size: 28, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.top, 18)

                if let description, !description.isEmpty {
                    Text(description)
                        .font(GampetooFont.font(size: 14, weight: .regular))
                        .foregroundStyle(Color.white.opacity(0.88))
                        .multilineTextAlignment(.center)
                        .padding(.top, 12)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 30)
            .padding(.horizontal, 24)
            .gampetooGlassPanel(cornerRadius: 32)
        }
        .buttonStyle(.plain)
        .disabled(onTap == nil)
    }
}

/// Exact match to `src/components/InfoCard.tsx`.
public struct GampetooInfoCard: View {
    public let systemImage: String
    public let title: String
    public let value: String
    public var accentColor: Color = .white

    public var body: some View {
        VStack(spacing: 0) {
            Image(systemName: systemImage)
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(accentColor)
                .padding(.bottom, 14)

            Text(title)
                .font(GampetooFont.font(size: 13.5, weight: .regular))
                .foregroundStyle(Color.white.opacity(0.88))

            Text(value)
                .font(GampetooFont.font(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, minHeight: 140)
        .padding(.vertical, 20)
        .padding(.horizontal, 14)
        .gampetooGlassPanel(cornerRadius: 24)
    }
}
