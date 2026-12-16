import SwiftUI
import GampetooCore

/// Port of `src/pages/SetupProgramPage.tsx`: intro slider + ورود / ثبت نام, then the login or signup form.
/// Full-screen; draws its own mesh background. On success `GampetooStore.currentUsername` becomes non-nil
/// and `onAuthenticated` is called after the post-login sync (web: `window.location.replace("/")`).
public struct SetupProgramPageView: View {
    private enum Mode { case choose, login, signup }

    private let onAuthenticated: () -> Void

    @Environment(GampetooStore.self) private var store

    @State private var selectedMode: Mode?
    @State private var name = ""
    @State private var username = ""
    @State private var pin = ""
    @State private var confirmPin = ""
    @State private var busy = false
    @State private var error: String?

    public init(onAuthenticated: @escaping () -> Void = {}) {
        self.onAuthenticated = onAuthenticated
    }

    private var syncEnabled: Bool { store.supabase.isConfigured }
    // Without a configured server there are no accounts to check, so it opens on the password-less signup.
    private var mode: Mode { selectedMode ?? (syncEnabled ? .choose : .signup) }

    public var body: some View {
        GeometryReader { geo in
            ScrollView(.vertical, showsIndicators: false) {
                Group {
                    if mode == .choose { choose } else { form }
                }
                .frame(maxWidth: 576)
                .padding(.horizontal, 24)
                .frame(maxWidth: .infinity, minHeight: geo.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
        }
        .background(GampetooMeshBackground())
        .environment(\.layoutDirection, .rightToLeft)
    }

    private var brand: some View {
        VStack(spacing: 16) {
            GampetooIntroMascot()
                .frame(width: 96, height: 96)
            Text("Gampetoo")
                .font(GampetooFont.font(size: 30, weight: .bold))
                .foregroundStyle(.white)
        }
    }

    private var choose: some View {
        VStack(spacing: 0) {
            brand.padding(.top, 16)
            Spacer(minLength: 32)
            AuthIntroSliderView()
            Spacer(minLength: 32)
            HStack(spacing: 12) {
                bigButton("ورود") { go(.login) }
                Button { go(.signup) } label: {
                    bigLabel("ثبت نام").gampetooSelectorPill(cornerRadius: 16)
                }
                .buttonStyle(GampetooPressScaleStyle())
            }
        }
        .padding(.vertical, 32)
    }

    private var form: some View {
        VStack(spacing: 32) {
            brand
            VStack(spacing: 16) {
                if mode == .signup {
                    field("اسم خودت رو وارد کن", text: $name, ltr: false)
                        .textContentType(.name)
                }
                field("نام کاربری خودت رو وارد کن", text: usernameBinding, ltr: true)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.asciiCapable)
                    .textContentType(.username)
                if mode == .login {
                    secureField("رمز عبورت رو وارد کن", text: $pin)
                } else if syncEnabled {
                    secureField("رمز خودت رو وارد کن (حداقل \(DateUtility.toPersianDigits(String(AuthSetupLogic.minPinLength))) کاراکتر)", text: $pin)
                    secureField("تکرار رمز عبور", text: $confirmPin)
                }

                if let error, !error.isEmpty {
                    Text(error)
                        .font(GampetooFont.font(size: 14))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                }

                bigButton(busy ? "..." : (mode == .login ? "ورود" : "ثبت نام"), action: submit)
                    .disabled(!canSubmit)
                    .opacity(canSubmit ? 1 : 0.4)

                if mode == .login || syncEnabled {
                    Button { go(.choose) } label: {
                        Text("بازگشت")
                            .font(GampetooFont.font(size: 14))
                            .underline()
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(busy)
                    .opacity(busy ? 0.4 : 1)
                }
            }
            .padding(24)
            .gampetooGlassPanel(cornerRadius: 16)
            .onChange(of: [name, username, pin, confirmPin]) { error = nil }
        }
        .padding(.vertical, 40)
    }

    private var usernameBinding: Binding<String> {
        Binding(get: { username }, set: { username = AuthSetupLogic.sanitizeUsername($0) })
    }

    private var canSubmit: Bool {
        mode == .login
            ? AuthSetupLogic.canSubmitLogin(busy: busy, username: username, pin: pin)
            : AuthSetupLogic.canSubmitSignup(busy: busy, syncEnabled: syncEnabled, name: name, username: username, pin: pin, confirmPin: confirmPin)
    }

    private func field(_ placeholder: String, text: Binding<String>, ltr: Bool) -> some View {
        TextField("", text: text, prompt: prompt(placeholder))
            .onSubmit(submit)
            .modifier(AuthFieldStyle(ltr: ltr))
    }

    private func secureField(_ placeholder: String, text: Binding<String>) -> some View {
        SecureField("", text: text, prompt: prompt(placeholder))
            .keyboardType(.numberPad)
            .onSubmit(submit)
            .modifier(AuthFieldStyle(ltr: true))
    }

    private func prompt(_ text: String) -> Text {
        Text(text).foregroundColor(.white.opacity(0.5))
    }

    private func bigLabel(_ title: String) -> some View {
        Text(title)
            .font(GampetooFont.font(size: 20, weight: .bold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .contentShape(Rectangle())
    }

    private func bigButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            bigLabel(title).gampetooGlassAction(cornerRadius: 16)
        }
        .buttonStyle(GampetooPressScaleStyle())
    }

    private func go(_ next: Mode) {
        selectedMode = next
        error = nil
        store.clearAuthError()
    }

    private func submit() {
        let current = mode
        guard current != .choose, canSubmit else { return }
        error = nil
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        if current == .signup,
           let message = AuthSetupLogic.signupValidationError(username: user, pin: pin, confirmPin: confirmPin, syncEnabled: syncEnabled) {
            error = message
            return
        }
        // Pin the mode: it must not be re-derived while the request is in flight.
        selectedMode = current
        busy = true
        let store = self.store
        Task { @MainActor in
            let ok = current == .login
                ? await store.signIn(username: user, pin: pin)
                : await store.signUp(username: user, pin: pin, name: name)
            busy = false
            if ok {
                onAuthenticated()
            } else {
                error = store.lastError ?? (current == .login ? "ورود ناموفق بود." : "ثبت‌نام ناموفق بود.")
            }
        }
    }
}

/// `glass-chip glass-static w-full rounded-xl p-4 text-center text-white`.
private struct AuthFieldStyle: ViewModifier {
    let ltr: Bool

    func body(content: Content) -> some View {
        content
            .font(GampetooFont.font(size: 16))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .environment(\.layoutDirection, ltr ? .leftToRight : .rightToLeft)
            .padding(16)
            .gampetooGlassChip(cornerRadius: 12)
    }
}
