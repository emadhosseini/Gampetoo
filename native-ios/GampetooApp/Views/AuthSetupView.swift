import SwiftUI
import GampetooCore

public struct AuthSetupView: View {
    @Environment(GampetooStore.self) private var store

    @State private var username = ""
    @State private var pin = ""
    @State private var isLoading = false

    public var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                Spacer(minLength: 32)

                BundleAssetImage("Gampetoo", ext: "png")
                    .scaledToFit()
                    .frame(width: 112, height: 112)
                    .shadow(color: .black.opacity(0.35), radius: 18, x: 0, y: 10)

                VStack(spacing: 8) {
                    Text("گمپتو")
                        .font(GampetooFont.font(size: 32, weight: .bold))
                        .foregroundStyle(.white)
                    Text("برنامه تمرینی و غذایی روزانه — نسخه بومی iOS")
                        .font(GampetooFont.font(size: 14, weight: .regular))
                        .foregroundStyle(Color.white.opacity(0.8))
                        .multilineTextAlignment(.center)
                }

                VStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("نام کاربری")
                            .font(GampetooFont.font(size: 13, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.8))
                        TextField("مثلاً emad", text: $username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(GampetooFont.font(size: 16, weight: .medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)
                            .gampetooGlassChip(cornerRadius: 16)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("رمز عبور (حداقل ۶ کاراکتر)")
                            .font(GampetooFont.font(size: 13, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.8))
                        SecureField("••••••", text: $pin)
                            .font(GampetooFont.font(size: 16, weight: .medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)
                            .gampetooGlassChip(cornerRadius: 16)
                    }

                    if let error = store.lastError, !error.isEmpty {
                        Text(error)
                            .font(GampetooFont.font(size: 13, weight: .medium))
                            .foregroundStyle(GampetooColors.proteinUnder)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    Button {
                        Task {
                            isLoading = true
                            _ = await store.signInOrSignUp(username: username, pin: pin)
                            isLoading = false
                        }
                    } label: {
                        HStack(spacing: 10) {
                            if isLoading {
                                ProgressView()
                                    .tint(GampetooColors.avocadoYellow)
                            }
                            Text(isLoading ? "در حال اتصال..." : "ورود یا ساخت حساب")
                                .font(GampetooFont.font(size: 16, weight: .bold))
                                .foregroundStyle(GampetooColors.avocadoYellow)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .gampetooGlassAction(cornerRadius: 20)
                    }
                    .buttonStyle(.plain)
                    .disabled(isLoading || username.trimmingCharacters(in: .whitespaces).isEmpty || pin.count < 6)
                    .opacity((username.trimmingCharacters(in: .whitespaces).isEmpty || pin.count < 6) ? 0.55 : 1)
                }
                .padding(22)
                .gampetooGlassPanel(cornerRadius: 30)
                .padding(.horizontal, 20)

                if !store.supabase.isConfigured {
                    Text("حالت آفلاین: تنظیمات Supabase در LocalSecrets.xcconfig وارد نشده است.")
                        .font(GampetooFont.font(size: 12, weight: .regular))
                        .foregroundStyle(GampetooColors.avocadoYellow.opacity(0.85))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                }
            }
            .padding(.bottom, 40)
        }
        .scrollDismissesKeyboard(.interactively)
    }
}
