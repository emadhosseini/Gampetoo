import SwiftUI

/// Port of `UpdateModal.tsx` (pure UI): card content for `.gampetooModal`. Lucide `RefreshCw` -> `arrow.clockwise`.
/// The web opens it with backdrop dismissal disabled; the caller owns detection and the update action.
struct UpdateModalCard: View {
    let currentVersion: String
    let newVersion: String?
    let updating: Bool
    let onLater: () -> Void
    let onUpdate: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: "arrow.clockwise")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(GampetooColors.avocadoYellow)
                .frame(width: 48, height: 48)
                .gampetooGlassChip(cornerRadius: 24)

            Text("نسخه جدید آماده است")
                .font(GampetooFont.font(size: 18, weight: .bold))
                .padding(.top, 16)

            Text("نسخه جدید منتشر شده است.\nبرای استفاده از آخرین امکانات و رفع باگ‌ها برنامه را بروزرسانی کنید.")
                .font(GampetooFont.font(size: 14, weight: .regular))
                .lineSpacing(6)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)

            HStack(spacing: 24) {
                versionColumn("نسخه فعلی", currentVersion)
                if let newVersion { versionColumn("نسخه جدید", newVersion) }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .gampetooGlassChip(cornerRadius: 12)
            .padding(.top, 16)

            HStack(spacing: 12) {
                Button(action: onLater) {
                    Text("بعداً")
                        .font(GampetooFont.font(size: 16, weight: .medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.30), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button(action: onUpdate) {
                    Text(updating ? "..." : "بروزرسانی")
                        .font(GampetooFont.font(size: 16, weight: .bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .gampetooGlassAction(cornerRadius: 16)
                }
                .buttonStyle(GampetooPressScaleStyle())
            }
            .disabled(updating)
            .opacity(updating ? 0.4 : 1)
            .padding(.top, 24)
        }
        .foregroundStyle(.white)
        .environment(\.layoutDirection, .rightToLeft)
    }

    private func versionColumn(_ label: String, _ value: String) -> some View {
        VStack(spacing: 4) {
            Text(label).font(GampetooFont.font(size: 12, weight: .regular))
            Text(value)
                .font(GampetooFont.font(size: 16, weight: .bold))
                .environment(\.layoutDirection, .leftToRight)
        }
    }
}
