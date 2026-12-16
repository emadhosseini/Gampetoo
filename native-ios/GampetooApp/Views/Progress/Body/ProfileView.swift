import SwiftUI
import GampetooCore

/// Port of `src/pages/ProfilePage.tsx` with all of its modals (account edit incl. logout / delete account, weight,
/// height, birth date) and the BMI card. Plain content with web page padding (`px-5 pb-5 pt-10`); the host supplies
/// scrolling and a full-screen frame. Modals use `.gampetooModal`, so put a `.gampetooModalHost()` outside the host's
/// ScrollView for them to centre on the screen.
///
/// Logout and account deletion end in `GampetooStore.signOut()`; the root shell reacts to `store.isSignedIn`.
///
/// ```swift
/// ScrollView { ProfileView(onBack: { pop() }) }.gampetooModalHost()
/// ```
public struct ProfileView: View {
    @Environment(GampetooStore.self) private var store
    let onBack: () -> Void

    @State private var accountOpen = false
    @State private var weightOpen = false
    @State private var heightOpen = false
    @State private var birthOpen = false

    public init(onBack: @escaping () -> Void) {
        self.onBack = onBack
    }

    public var body: some View { content }

    private var content: some View {
        _ = store.revision
        let username = store.currentUsername ?? ""
        let profile = UserProfileEngine(store: store.kvStore)
        let gender = profile.getGender(username: username)
        let weight = WeightEngine(store: store.kvStore).getLatestWeight(username: username)
        let height = profile.getHeight(username: username)
        let birth = profile.getBirthDate(username: username)
        let age = profile.getAge(username: username)
        let calendar = profile.getCalendarPreference(username: username)

        let birthText: String = birth.map { iso in
            let date = BirthDateCalendar.formatDisplayFull(iso, preference: calendar)
            return age.map { "\(date) · \(BodyFormat.fa($0)) سال" } ?? date
        } ?? "ثبت نشده"

        return VStack(spacing: 16) {
            BodyPageHeader(title: "حساب کاربری", titleSize: 24, onBack: onBack)

            Button { accountOpen = true } label: {
                HStack(spacing: 16) {
                    BundleAssetImage(CharacterIcons.avatarIconName(gender: gender))
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 96, height: 96)
                        .background(Color.white.opacity(0.10))
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .accessibilityHidden(true)

                    Text(profile.getName(username: username) ?? "")
                        .font(GampetooFont.font(size: 16, weight: .bold))
                        .foregroundStyle(.white)

                    Spacer(minLength: 0)

                    // lucide ChevronLeft (points to the physical left in the RTL page).
                    Image(systemName: "chevron.left")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .environment(\.layoutDirection, .leftToRight)
                        .frame(width: 44, height: 44)
                        .gampetooGlassChip(cornerRadius: 22)
                        .accessibilityHidden(true)
                }
                .padding(20)
                .gampetooGlassPanel(cornerRadius: 24)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            HStack(spacing: 16) {
                tile(title: "وزن", value: weight.map { "\(BodyFormat.fa($0)) کیلوگرم" } ?? "ثبت نشده") {
                    weightOpen = true
                }
                tile(title: "قد", value: height.map { "\(BodyFormat.fa($0)) سانتی‌متر" } ?? "ثبت نشده") {
                    heightOpen = true
                }
            }

            tile(title: "تاریخ تولد", value: birthText) { birthOpen = true }

            BmiCardView(weightKg: weight, heightCm: height)
        }
        .padding(.horizontal, 20)
        .padding(.top, 40)
        .padding(.bottom, 20)
        .gampetooModal(isPresented: $accountOpen, title: "حساب کاربری") {
            AccountEditModalContent(isPresented: $accountOpen)
                .environment(store)
        }
        .gampetooModal(isPresented: $heightOpen, title: "قد") {
            HeightModalContent(isPresented: $heightOpen)
                .environment(store)
        }
        .gampetooModal(isPresented: $birthOpen, title: "تاریخ تولد") {
            BirthDateModalContent(isPresented: $birthOpen)
                .environment(store)
        }
        .gampetooModal(isPresented: $weightOpen, title: "وزن") {
            WeightModalContent(isPresented: $weightOpen)
                .environment(store)
        }
    }

    private func tile(title: String, value: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Text(title)
                    .font(GampetooFont.font(size: 18, weight: .bold))
                Text(value)
                    .font(GampetooFont.font(size: 14))
            }
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(16)
            .gampetooGlassPanel(cornerRadius: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Port of `BmiCard.tsx`.
struct BmiCardView: View {
    let weightKg: Double?
    let heightCm: Double?

    var body: some View {
        Group {
            if let weightKg, let heightCm {
                filled(BmiCalculator.bmi(weightKg: weightKg, heightCm: heightCm))
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("BMI")
                        .font(GampetooFont.font(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                    Text(BmiCalculator.missingMessage(hasWeight: weightKg != nil, hasHeight: heightCm != nil))
                        .font(GampetooFont.font(size: 14))
                        .foregroundStyle(Color.white.opacity(0.6))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(20)
        .gampetooGlassPanel(cornerRadius: 24)
    }

    private func filled(_ bmi: Double) -> some View {
        let zone = BmiCalculator.zone(for: bmi)
        let color = Color(bodyHex: zone.colorHex)
        let percent = BmiCalculator.bmiToPercent(bmi)
        let zones = BmiCalculator.zones

        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("BMI")
                Text(BodyFormat.faDigits(String(format: "%.1f", bmi)))
            }
            .font(GampetooFont.font(size: 18, weight: .bold))
            .foregroundStyle(.white)

            Text(zone.label)
                .font(GampetooFont.font(size: 16, weight: .bold))
                .foregroundStyle(color)
                .padding(.top, 2)

            Rectangle()
                .fill(Color.white.opacity(0.10))
                .frame(height: 1)
                .padding(.top, 12)

            Text(zone.message)
                .font(GampetooFont.font(size: 14))
                .lineSpacing(2)
                .foregroundStyle(Color.white.opacity(0.6))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 12)

            // Physical coordinates: the lowest zone sits at the right edge, values grow leftward.
            VStack(spacing: 0) {
                GeometryReader { geo in
                    ForEach(Array(BmiCalculator.boundaries.enumerated()), id: \.offset) { i, value in
                        Text(BodyFormat.faDigits(String(format: "%.1f", value)))
                            .font(GampetooFont.font(size: 12))
                            .foregroundStyle(Color.white.opacity(0.6))
                            .fixedSize()
                            .position(x: geo.size.width * (1 - Double(i + 1) / Double(zones.count)), y: 8)
                    }
                }
                .frame(height: 20)
                .environment(\.layoutDirection, .leftToRight)

                GeometryReader { geo in
                    HStack(spacing: 4) {
                        ForEach(Array(zones.reversed().enumerated()), id: \.offset) { _, z in
                            Capsule().fill(Color(bodyHex: z.colorHex))
                        }
                    }
                    Circle()
                        .fill(Color.white)
                        .overlay(Circle().strokeBorder(color, lineWidth: 2))
                        .frame(width: 14, height: 14)
                        .position(x: geo.size.width * (1 - percent / 100), y: 4)
                        .accessibilityHidden(true)
                }
                .frame(height: 8)
                .environment(\.layoutDirection, .leftToRight)

                HStack(spacing: 4) {
                    ForEach(zones, id: \.label) { z in
                        Text(z.label)
                            .font(GampetooFont.font(size: 12))
                            .foregroundStyle(z == zone ? Color(bodyHex: z.colorHex) : Color.white.opacity(0.55))
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.top, 8)
            }
            .padding(.top, 16)
        }
    }
}
