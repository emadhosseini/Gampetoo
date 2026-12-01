import SwiftUI
import GampetooCore

public struct SideMenuSheet: View {
    @Environment(GampetooStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var syncFeedback: String?

    private var username: String { store.currentUsername ?? "" }

    public var body: some View {
        ZStack {
            GampetooMeshBackground()

            ScrollView {
                VStack(spacing: 16) {
                    HStack {
                        Text("تنظیمات و حساب کاربری")
                            .font(GampetooFont.font(size: 20, weight: .bold))
                            .foregroundStyle(.white)
                        Spacer()
                        Button("بستن") { dismiss() }
                            .font(GampetooFont.font(size: 14, weight: .semibold))
                            .foregroundStyle(GampetooColors.avocadoYellow)
                    }
                    .padding(.top, 18)

                    VStack(spacing: 10) {
                        BundleAssetImage(CharacterIcons.avatarIconName(gender: nil), ext: "webp")
                            .scaledToFit()
                            .frame(width: 68, height: 68)
                            .clipShape(Circle())
                        Text(username)
                            .font(GampetooFont.font(size: 18, weight: .bold))
                            .foregroundStyle(.white)
                        Text(store.supabase.isConfigured ? "متصل به همگام‌سازی ابری Supabase" : "حالت محلی (آفلاین)")
                            .font(GampetooFont.font(size: 12.5, weight: .regular))
                            .foregroundStyle(Color.white.opacity(0.72))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(20)
                    .gampetooGlassPanel(cornerRadius: 24)

                    Button {
                        Task {
                            GampetooHaptics.light()
                            await store.syncNow()
                            syncFeedback = "همگام‌سازی با سرور انجام شد."
                            GampetooHaptics.success()
                        }
                    } label: {
                        HStack {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .foregroundStyle(GampetooColors.avocadoYellow)
                            Text(store.isSyncing ? "در حال همگام‌سازی..." : "همگام‌سازی الان")
                                .font(GampetooFont.font(size: 15, weight: .bold))
                                .foregroundStyle(.white)
                            Spacer()
                            if store.isSyncing {
                                ProgressView().tint(GampetooColors.avocadoYellow)
                            }
                        }
                        .padding(16)
                        .gampetooGlassAction(cornerRadius: 18)
                    }
                    .buttonStyle(.plain)

                    if let syncFeedback {
                        Text(syncFeedback)
                            .font(GampetooFont.font(size: 13, weight: .medium))
                            .foregroundStyle(GampetooColors.avocadoLime)
                    }

                    Button {
                        GampetooHaptics.light()
                        GampetooHealthManager.shared.requestAuthorization { _, _ in }
                    } label: {
                        HStack {
                            Image(systemName: "heart.fill")
                                .foregroundStyle(.pink)
                            Text("اتصال به Apple Health")
                                .font(GampetooFont.font(size: 15, weight: .semibold))
                                .foregroundStyle(.white)
                            Spacer()
                        }
                        .padding(16)
                        .gampetooGlassPanel(cornerRadius: 18)
                    }
                    .buttonStyle(.plain)

                    Button {
                        GampetooHaptics.medium()
                        store.signOut()
                        dismiss()
                    } label: {
                        HStack {
                            Image(systemName: "rectangle.portrait.and.arrow.right")
                                .foregroundStyle(GampetooColors.proteinUnder)
                            Text("خروج از حساب کاربری")
                                .font(GampetooFont.font(size: 15, weight: .bold))
                                .foregroundStyle(GampetooColors.proteinUnder)
                            Spacer()
                        }
                        .padding(16)
                        .gampetooGlassPanel(cornerRadius: 18)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .preferredColorScheme(.dark)
    }
}
