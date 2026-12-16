import SwiftUI
import GampetooCore

/// Body of `AccountEditModal.tsx` (presented with `.gampetooModal(title: "حساب کاربری")`): name, gender, save,
/// logout and delete-account with the web's confirmation texts.
struct AccountEditModalContent: View {
    @Environment(GampetooStore.self) private var store
    @Binding var isPresented: Bool

    @State private var name = ""
    @State private var gender: Gender?
    @State private var loaded = false
    @State private var confirmLogout = false
    @State private var confirmDelete = false
    @State private var deleting = false
    @State private var deleteError: String?

    var body: some View {
        VStack(spacing: 16) {
            TextField(
                "", text: $name,
                prompt: Text("اسم خودتو وارد کن").foregroundStyle(Color.white.opacity(0.5)))
                .font(GampetooFont.font(size: 16))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .padding(16)
                .gampetooGlassChip(cornerRadius: 12)

            HStack(spacing: 12) {
                genderButton(.male, "مرد")
                genderButton(.female, "زن")
            }

            Button(action: save) {
                Text("ذخیره")
                    .font(GampetooFont.font(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .gampetooGlassAction(cornerRadius: 16)
            }
            .buttonStyle(GampetooPressScaleStyle())

            VStack(spacing: 8) {
                Button { confirmLogout = true } label: {
                    Text("خروج از حساب کاربری")
                        .font(GampetooFont.font(size: 14))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 8)
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.30), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                        .contentShape(Capsule())
                }
                .buttonStyle(GampetooPressScaleStyle())

                Button { confirmDelete = true } label: {
                    Text(deleting ? "در حال حذف…" : "پاک کردن حساب کاربری")
                        .font(GampetooFont.font(size: 12, weight: .bold))
                        .foregroundStyle(Color(bodyHex: "F87171"))
                }
                .buttonStyle(.plain)
                .disabled(deleting)
                .opacity(deleting ? 0.5 : 1)

                if let deleteError {
                    Text(deleteError)
                        .font(GampetooFont.font(size: 12))
                        .foregroundStyle(Color(bodyHex: "F87171"))
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.top, 8)
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            let username = store.currentUsername ?? ""
            let engine = UserProfileEngine(store: store.kvStore)
            name = engine.getName(username: username) ?? ""
            gender = engine.getGender(username: username)
        }
        .alert(
            "از حساب کاربریت خارج می‌شی و به صفحه اول برمی‌گردی. اطلاعات و تنظیمات این حساب پاک نمی‌شه و هر وقت دوباره با همین نام کاربری وارد بشی، همه‌چیز برمی‌گرده.\n\nادامه می‌دی؟",
            isPresented: $confirmLogout
        ) {
            Button("لغو", role: .cancel) {}
            Button("تأیید") {
                isPresented = false
                store.signOut()
            }
        }
        .alert(
            "حساب کاربریت به‌کلی حذف می‌شه: تمام اطلاعات برنامه، جلسات ثبت‌شده و پیشرفتت، هم روی این دستگاه و هم روی سرور. نام کاربریت هم آزاد می‌شه. امکان بازگردانی وجود نداره.\n\nمطمئنی؟",
            isPresented: $confirmDelete
        ) {
            Button("لغو", role: .cancel) {}
            Button("تأیید", role: .destructive) { Task { await deleteAccount() } }
        }
    }

    private func genderButton(_ value: Gender, _ label: String) -> some View {
        Button { gender = value } label: {
            Text(label)
                .font(GampetooFont.font(size: 16, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background {
                    if gender == value {
                        BodyGlassSelectedBackground(cornerRadius: 12)
                    } else {
                        Color.clear.gampetooGlassChip(cornerRadius: 12)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(GampetooPressScaleStyle())
    }

    private func save() {
        if let username = store.currentUsername {
            let engine = UserProfileEngine(store: store.kvStore)
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                engine.setName(trimmed, username: username)
                store.notifyMutation(baseKey: SyncKeys.userName)
            }
            if let gender {
                engine.setGender(gender, username: username)
                store.notifyMutation(baseKey: SyncKeys.userGender)
            }
        }
        isPresented = false
    }

    /// `deleteAccount` in `resetApplication.ts`: nothing local is touched unless the server delete succeeded,
    /// and nothing is pushed afterwards.
    @MainActor
    private func deleteAccount() async {
        deleteError = nil
        deleting = true
        let username = store.currentUsername
        do {
            try await store.supabase.deleteAccount()
        } catch {
            deleting = false
            deleteError = (error as? LocalizedError)?.errorDescription ?? "حذف حساب انجام نشد."
            return
        }
        if let username {
            store.wipeLocalData(username: username)
            await store.syncEngine.resetSyncMarkers(username: username)
        }
        isPresented = false
        store.signOut()
    }
}

/// Body of `HeightModal.tsx` + `HeightPicker.tsx` (100...230 cm wheel, default 170).
struct HeightModalContent: View {
    @Environment(GampetooStore.self) private var store
    @Binding var isPresented: Bool
    @State private var height: Int

    init(isPresented: Binding<Bool>) {
        _isPresented = isPresented
        _height = State(initialValue: -1)
    }

    var body: some View {
        VStack(spacing: 16) {
            // The wheel reads its selection once on appear, so it mounts only after the stored value is loaded.
            if height >= 0 {
                GampetooWheelColumn(values: Array(100...230), selection: $height, width: 80)
            } else {
                Color.clear.frame(height: 120)
            }
            QAPrimaryButton(title: "ذخیره", action: save)
            QAGhostButton(title: "بستن") { isPresented = false }
        }
        .onAppear {
            guard height < 0 else { return }
            let stored = UserProfileEngine(store: store.kvStore).getHeight(username: store.currentUsername ?? "") ?? 170
            height = Int(min(230, max(100, stored)).rounded())
        }
    }

    private func save() {
        if let username = store.currentUsername {
            UserProfileEngine(store: store.kvStore).setHeight(Double(height), username: username)
            store.notifyMutation(baseKey: SyncKeys.userHeight)
            GampetooHaptics.success()
        }
        isPresented = false
    }
}

/// Body of `WeightModal.tsx` + `WeightPicker.tsx`, as `.gampetooModal` content (same behaviour as `WeightLogSheet`,
/// but hoistable to the screen-level modal host like the page's other modals).
struct WeightModalContent: View {
    @Environment(GampetooStore.self) private var store
    @Binding var isPresented: Bool
    @State private var kg = -1
    @State private var grams = 0

    var body: some View {
        VStack(spacing: 16) {
            if kg >= 0 {
                HStack(spacing: 0) {
                    GampetooWheelColumn(values: Array(0...250), selection: $kg, width: 64)
                    Text(".")
                        .font(GampetooFont.font(size: 24, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.bottom, 4)
                    GampetooWheelColumn(
                        values: Array(0...99), selection: $grams,
                        format: { BodyFormat.faDigits(String(format: "%02d", $0)) }, width: 56)
                }
                .environment(\.layoutDirection, .leftToRight)
                .frame(maxWidth: .infinity)
            } else {
                Color.clear.frame(height: 120)
            }
            QAPrimaryButton(title: "ذخیره", action: save)
            QAGhostButton(title: "بستن") { isPresented = false }
        }
        .onAppear {
            guard kg < 0 else { return }
            let latest = WeightEngine(store: store.kvStore).getLatestWeight(username: store.currentUsername ?? "") ?? 70
            let clamped = min(250, max(0, latest))
            var k = Int(clamped.rounded(.down))
            var g = Int(((clamped - Double(k)) * 100).rounded())
            if g >= 100 { g = 0; k = min(250, k + 1) }
            grams = g
            kg = k
        }
    }

    private func save() {
        if let username = store.currentUsername {
            let value = ((Double(kg) + Double(grams) / 100) * 100).rounded() / 100
            WeightEngine(store: store.kvStore).logWeight(value, username: username)
            store.notifyMutation(baseKey: SyncKeys.weightLog)
            GampetooHaptics.success()
        }
        isPresented = false
    }
}

/// Body of `BirthDateModal.tsx` + `BirthDatePicker.tsx`: year / month / day wheels in the preferred calendar,
/// always stored as a Gregorian ISO date, live age underneath.
struct BirthDateModalContent: View {
    @Environment(GampetooStore.self) private var store
    @Binding var isPresented: Bool
    @State private var iso: String?
    @State private var jalali = true

    var body: some View {
        VStack(spacing: 16) {
            if let iso {
                wheels(iso)
                Text(UserProfileEngine.ageFromBirthDate(iso).map { "\(BodyFormat.fa($0)) سال" } ?? "تاریخ نامعتبر")
                    .font(GampetooFont.font(size: 14))
                    .foregroundStyle(Color.white.opacity(0.7))
            } else {
                Color.clear.frame(height: 120)
            }
            QAPrimaryButton(title: "ذخیره", action: save)
            QAGhostButton(title: "بستن") { isPresented = false }
        }
        .onAppear {
            guard iso == nil else { return }
            let engine = UserProfileEngine(store: store.kvStore)
            let username = store.currentUsername ?? ""
            jalali = engine.getCalendarPreference(username: username) == .jalali
            iso = engine.getBirthDate(username: username) ?? "1995-01-01"
        }
    }

    private func wheels(_ value: String) -> some View {
        let (year, month, day): (Int, Int, Int) = {
            if jalali {
                let j = BirthDateCalendar.gregorianISOToJalali(value)
                return (j.year, j.month, j.day)
            }
            let p = value.split(separator: "-").compactMap { Int($0) }
            return (p[0], p[1], p[2])
        }()
        let bounds = BirthDateCalendar.yearBounds(jalali: jalali)
        let dayCount = jalali
            ? BirthDateCalendar.daysInJalaliMonth(year: year, month: month)
            : BirthDateCalendar.daysInGregorianMonth(year: year, month: month)
        let toISO: (Int, Int, Int) -> String = jalali
            ? { BirthDateCalendar.jalaliToGregorianISO(year: $0, month: $1, day: $2) }
            : { BirthDateCalendar.gregorianISO(year: $0, month: $1, day: $2) }
        let names = jalali ? BirthDateCalendar.jalaliMonthNames : BirthDateCalendar.gregorianMonthNames
        let clampedDay = min(day, dayCount)

        return HStack(spacing: 8) {
            GampetooWheelColumn(
                values: Array(stride(from: bounds.max, through: bounds.min, by: -1)),
                selection: Binding(get: { year }, set: { iso = toISO($0, month, day) }),
                width: 80)
            BodyWheelColumn(
                values: Array(1...12),
                selection: Binding(get: { month }, set: { iso = toISO(year, $0, day) }),
                format: { names[$0 - 1] },
                fontSize: 18,
                width: 128)
            GampetooWheelColumn(
                values: Array(1...dayCount),
                selection: Binding(get: { clampedDay }, set: { iso = toISO(year, month, $0) }),
                width: 64)
                .id("days-\(jalali)-\(dayCount)")
        }
        .frame(maxWidth: .infinity)
    }

    private func save() {
        if let iso, let username = store.currentUsername {
            UserProfileEngine(store: store.kvStore).setBirthDate(iso, username: username)
            store.notifyMutation(baseKey: SyncKeys.userBirthDate)
            GampetooHaptics.success()
        }
        isPresented = false
    }
}
