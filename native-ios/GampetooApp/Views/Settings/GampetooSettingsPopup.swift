import SwiftUI
import UIKit
import GampetooCore

/// Port of `src/components/settings/SettingsSidebar.tsx` (the "تنظیمات" popup). This is card *content* only:
/// present it with `.gampetooModal(isPresented: $open) { GampetooSettingsPopup { open = false } }`.
///
/// As on the web, edits live in local state until "ذخیره" is tapped; closing discards them. The view is
/// re-created on every presentation, so saved values are read once, in `onAppear`.
/// Lucide `X` -> SF Symbol `xmark`.
struct GampetooSettingsPopup: View {
    @Environment(GampetooStore.self) private var store
    private let onClose: () -> Void
    private let onReset: () -> Void
    @State private var resetConfirmOpen = false

    @State private var calendar: CalendarPreference = .jalali
    @State private var weekStart = "monday"
    @State private var calorieMode: CalorieTrackingMode = .perMeal
    @State private var restText = "90"
    @State private var prefs = NotificationPrefs.default
    @State private var feedback: String?
    @State private var testingPush = false
    @State private var hasPushToken = false
    @State private var healthEnabled = false
    @State private var healthSummary: CachedHealthSummary?
    @State private var syncingHealth = false
    @State private var syncingCloud = false
    @State private var watchStatus: [String: Any] = [:]
    @State private var saved = false
    @State private var saving = false
    @State private var confirmModeChange = false
    @State private var loaded = false

    /// - Parameter onReset: called after the factory reset finished (the popup also closes itself).
    init(onReset: @escaping () -> Void = {}, onClose: @escaping () -> Void) {
        self.onReset = onReset
        self.onClose = onClose
    }

    private var username: String { store.currentUsername ?? "" }

    var body: some View {
        VStack(spacing: 0) {
            Capsule()
                .fill(Color.white.opacity(0.25))
                .frame(width: 40, height: 4)
                .padding(.bottom, 12)
                .accessibilityHidden(true)

            HStack {
                Text("تنظیمات")
                    .font(GampetooFont.font(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .gampetooGlassChip(cornerRadius: 18)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("بستن")
            }

            VStack(spacing: 0) {
                row("تقویم") {
                    SettingsSegmentedControl(
                        options: [(CalendarPreference.jalali, "شمسی"), (.gregorian, "میلادی")],
                        selection: $calendar)
                }
                divider
                row("روز شروع هفته") {
                    SettingsSegmentedControl(
                        options: [("saturday", "شنبه"), ("monday", "دوشنبه")],
                        selection: $weekStart)
                }
                divider
                row("روش ثبت کالری") {
                    SettingsSegmentedControl(
                        options: [(CalorieTrackingMode.perMeal, "وعده‌ای"), (.daily, "روزانه")],
                        selection: $calorieMode)
                }
                divider
                row("زمان استراحت پیش‌فرض") { restField }
                divider
                row("اعلان اتمام استراحت") {
                    GampetooLimeToggle(isOn: prefs.restTimerAlert) { prefs.restTimerAlert.toggle() }
                }
                divider
                row("یادآور تمرین روزانه") {
                    HStack(spacing: 8) {
                        if prefs.workoutReminderEnabled { timeField }
                        GampetooLimeToggle(isOn: prefs.workoutReminderEnabled) { prefs.workoutReminderEnabled.toggle() }
                    }
                }
                divider
                row("یادآور نوشیدن آب") {
                    GampetooLimeToggle(isOn: prefs.waterRemindersEnabled) { prefs.waterRemindersEnabled.toggle() }
                }
                divider
                row("اعلان‌های سرور (Push)") {
                    HStack(spacing: 8) {
                        if prefs.pushEnabled && hasPushToken {
                            chipButton(testingPush ? "در حال ارسال..." : "تست پوش",
                                       color: GampetooColors.avocadoYellow, disabled: testingPush, action: testPush)
                        }
                        GampetooLimeToggle(isOn: prefs.pushEnabled) { prefs.pushEnabled.toggle() }
                    }
                }
                divider
                row("همگام‌سازی Apple Health") {
                    HStack(spacing: 8) {
                        if healthEnabled {
                            chipButton(syncingHealth ? "در حال دریافت..." : "بروزرسانی",
                                       color: GampetooColors.avocadoLime, disabled: syncingHealth, action: refreshHealth)
                        }
                        GampetooLimeToggle(isOn: healthEnabled, onChange: toggleHealth)
                    }
                }
                if healthEnabled, let summary = healthSummary {
                    divider
                    HStack {
                        Text("امروز در Apple Health")
                        Spacer()
                        Text("\(fa(summary.steps)) قدم · \(fa(summary.activeCalories)) کالری")
                    }
                    .font(GampetooFont.font(size: 12, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.6))
                    .padding(.vertical, 8)
                }
                divider
                row("اتصال Apple Watch") {
                    HStack(spacing: 8) {
                        Text(watchLabel)
                            .font(GampetooFont.font(size: 12, weight: .regular))
                            .foregroundStyle(Color.white.opacity(0.6))
                        chipButton("ارسال", color: .white) {
                            GampetooWatchContext.push(store: store)
                            feedback = "اطلاعات امروز به اپل واچ ارسال شد ⌚"
                        }
                    }
                }
                divider
                row("همگام‌سازی ابری") {
                    chipButton(syncingCloud ? "در حال همگام‌سازی..." : "همگام‌سازی الان",
                               color: GampetooColors.avocadoYellow, horizontal: 14,
                               disabled: syncingCloud, action: syncCloud)
                }
                if let feedback {
                    divider
                    Text(feedback)
                        .font(GampetooFont.font(size: 12, weight: .regular))
                        .foregroundStyle(GampetooColors.avocadoYellow)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                divider
                row("تم", disabled: true) {
                    SettingsSegmentedControl(
                        options: [("dark", "تاریک"), ("light", "روشن")],
                        selection: .constant(store.nutritionEngine.getAppSettings(username: username).theme))
                }
                divider
                row("زبان", disabled: true) {
                    SettingsSegmentedControl(
                        options: [("fa", "فارسی"), ("en", "English")],
                        selection: .constant("fa"))
                }
                divider
                row("واحد وزن", disabled: true) {
                    SettingsSegmentedControl(
                        options: [("kg", "کیلوگرم"), ("lb", "پوند")],
                        selection: .constant(store.nutritionEngine.getAppSettings(username: username).weightUnit))
                }
            }
            .padding(.top, 8)

            Button(action: saveTapped) {
                Text(saved ? "ذخیره شد ✅" : "ذخیره")
                    .font(GampetooFont.font(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .gampetooGlassAction(cornerRadius: 16)
            }
            .buttonStyle(GampetooPressScaleStyle())
            .disabled(saving)
            .padding(.top, 16)

            // Native-only: factory reset (web `resetApplication`): wipes this account's data, keeps the account.
            Button {
                GampetooHaptics.medium()
                resetConfirmOpen = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.counterclockwise")
                    Text("بازنشانی کامل برنامه")
                        .font(GampetooFont.font(size: 14, weight: .bold))
                }
                .foregroundStyle(GampetooColors.proteinUnder)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, 8)
            .confirmationDialog("همه اطلاعات این حساب پاک می‌شود. ادامه می‌دهی؟", isPresented: $resetConfirmOpen, titleVisibility: .visible) {
                Button("بازنشانی", role: .destructive) {
                    RestTimerController.shared.endAll()
                    Task {
                        await store.resetApplication()
                        onClose()
                        onReset()
                    }
                }
                Button("انصراف", role: .cancel) {}
            }
        }
        .multilineTextAlignment(.leading)
        .environment(\.layoutDirection, .rightToLeft)
        .onAppear(perform: load)
        .alert("تغییر روش ثبت کالری", isPresented: $confirmModeChange) {
            Button("انصراف", role: .cancel) {}
            Button("ادامه", role: .destructive) {
                store.resetTodaysLog()
                commit()
            }
        } message: {
            Text("با تغییر روش ثبت کالری، غذاهایی که امروز ثبت کردی پاک می‌شن و قابل بازگردانی نیستن.\n\nادامه می‌دی؟")
        }
    }

    // MARK: Pieces

    private var divider: some View {
        Rectangle().fill(Color.white.opacity(0.10)).frame(height: 1)
    }

    private func row<Control: View>(
        _ label: String, disabled: Bool = false, @ViewBuilder control: () -> Control
    ) -> some View {
        HStack(spacing: 12) {
            Text(label)
                .font(GampetooFont.font(size: 14, weight: .medium))
                .foregroundStyle(.white)
            Spacer(minLength: 0)
            control()
        }
        .padding(.vertical, 12)
        .opacity(disabled ? 0.4 : 1)
        .disabled(disabled)
    }

    private func chipButton(
        _ title: String, color: Color, horizontal: CGFloat = 12, disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(GampetooFont.font(size: 12, weight: .medium))
                .foregroundStyle(color)
                .padding(.horizontal, horizontal)
                .padding(.vertical, 6)
                .gampetooGlassChip(cornerRadius: 999)
        }
        .buttonStyle(GampetooPressScaleStyle())
        .disabled(disabled)
        .opacity(disabled ? 0.5 : 1)
    }

    private var restField: some View {
        HStack(spacing: 6) {
            TextField("", text: $restText)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.center)
                .font(GampetooFont.font(size: 14, weight: .regular))
                .foregroundStyle(.white)
                .frame(width: 48)
                .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { note in
                    // web: onFocus -> select()
                    guard let field = note.object as? UITextField, field.text == restText else { return }
                    DispatchQueue.main.async { field.selectAll(nil) }
                }
            Text("ثانیه")
                .font(GampetooFont.font(size: 12, weight: .regular))
                .foregroundStyle(Color.white.opacity(0.5))
        }
        .frame(width: 160, height: 36)
        .gampetooGlassChip(cornerRadius: 18)
    }

    private var timeField: some View {
        DatePicker("", selection: timeBinding, displayedComponents: .hourAndMinute)
            .labelsHidden()
            .datePickerStyle(.compact)
            .colorScheme(.dark)
            // 24-hour, Latin digits, LTR — like the web's `<input type="time" dir="ltr">` value.
            .environment(\.locale, Locale(identifier: "en_GB"))
            .environment(\.calendar, Calendar(identifier: .gregorian))
            .environment(\.layoutDirection, .leftToRight)
            .scaleEffect(0.9)
            .frame(height: 32)
    }

    private var timeBinding: Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(
                    bySettingHour: prefs.workoutReminderHour, minute: prefs.workoutReminderMinute,
                    second: 0, of: Date()) ?? Date()
            },
            set: {
                let c = Calendar.current.dateComponents([.hour, .minute], from: $0)
                guard let h = c.hour, let m = c.minute else { return }
                prefs.workoutReminderHour = h
                prefs.workoutReminderMinute = m
            })
    }

    private var watchLabel: String {
        if watchStatus["watchAppInstalled"] as? Bool == true {
            return watchStatus["reachable"] as? Bool == true ? "متصل ✓" : "جفت‌شده"
        }
        return watchStatus["paired"] as? Bool == true ? "نصب نشده" : "جفت نشده"
    }

    private func fa(_ n: Int) -> String { DateUtility.toPersianDigits(String(n)) }

    // MARK: Actions

    private func load() {
        guard !loaded else { return }
        loaded = true
        let app = store.nutritionEngine.getAppSettings(username: username)
        calendar = store.nutritionEngine.getCalendarPreference(username: username)
        weekStart = app.weekStart
        calorieMode = store.nutritionEngine.getCalorieTrackingMode(username: username)
        restText = String(app.restSeconds)
        prefs = GampetooNotifications.shared.prefs(store: store)
        hasPushToken = GampetooNotifications.shared.savedApnsToken(store: store) != nil
        healthEnabled = GampetooHealthManager.shared.isHealthKitEnabled(store: store)
        healthSummary = GampetooHealthManager.shared.cachedSummary(store: store)
        watchStatus = GampetooWatchSessionManager.shared.status()
    }

    private func testPush() {
        GampetooHaptics.light()
        testingPush = true
        feedback = nil
        Task {
            feedback = await GampetooNotifications.shared.sendTestPush(store: store).message
            testingPush = false
        }
    }

    private func refreshHealth() {
        GampetooHaptics.light()
        syncingHealth = true
        feedback = nil
        Task {
            if let next = await GampetooHealthManager.shared.syncFromAppleHealth(store: store) {
                healthSummary = next
                feedback = "همگام شد: \(fa(next.steps)) قدم · \(fa(next.activeCalories)) کالری فعال"
            } else {
                feedback = "داده‌ای از Apple Health دریافت نشد."
            }
            syncingHealth = false
        }
    }

    private func toggleHealth() {
        let health = GampetooHealthManager.shared
        guard !healthEnabled else {
            health.setHealthKitEnabled(false, store: store)
            healthEnabled = false
            return
        }
        guard !syncingHealth else { return }
        syncingHealth = true
        Task {
            let res = await health.enableHealthKit(store: store)
            healthEnabled = res.ok
            if let summary = res.summary { healthSummary = summary }
            if res.ok {
                feedback = "Apple Health متصل شد ✅"
            } else if let error = res.error {
                feedback = error
            }
            syncingHealth = false
        }
    }

    private func syncCloud() {
        GampetooHaptics.light()
        syncingCloud = true
        feedback = nil
        Task {
            defer { syncingCloud = false }
            guard let user = store.currentUsername, store.supabase.isConfigured,
                  (try? await store.supabase.validAccessToken()) != nil else {
                feedback = "اتصال به سرور برقرار نشد."
                return
            }
            let changed = await store.syncEngine.syncNow(username: user)
            if !changed { feedback = "اطلاعات کاملاً به‌روز است ✅" }
        }
    }

    private func saveTapped() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        // Only a change away from an explicitly saved mode asks, and only if today has food logged.
        let raw = store.kvStore.get(SyncKeys.scoped(SyncKeys.calorieMode, username: username))
        let savedMode = raw.flatMap(CalorieTrackingMode.init(rawValue:))
        if let savedMode, savedMode != calorieMode, store.hasTodaysLoggedEntries() {
            confirmModeChange = true
        } else {
            commit()
        }
    }

    private func commit() {
        let engine = store.nutritionEngine
        let seconds = Int(QuickAddSupport.parseLocalizedNumber(restText) ?? 0)
        engine.setCalorieTrackingMode(calorieMode, username: username)
        engine.saveSettingsPopupValues(weekStart: weekStart, restSeconds: seconds, username: username)
        engine.setCalendarPreference(calendar, username: username)
        store.notifyMutation(baseKey: SyncKeys.appSettings)

        let notifications = GampetooNotifications.shared
        let next = prefs
        notifications.save(next, store: store)
        saving = true
        Task {
            let granted = await notifications.syncDailyReminders(next)
            if !granted && (next.workoutReminderEnabled || next.waterRemindersEnabled) {
                feedback = "اجازه اعلان در تنظیمات آیفون فعال نیست."
            } else if next.pushEnabled {
                let res = await notifications.registerForPush()
                if !res.ok, let error = res.error { feedback = error }
            }
            saved = true
            GampetooHaptics.success()
            // Web reloads the page 400ms after saving, which dismisses the popup.
            try? await Task.sleep(for: .milliseconds(400))
            saving = false
            onClose()
        }
    }
}

/// Two-option sliding pill: `glass-chip rounded-full p-1 h-9 w-40`, highlight white/15, spring(380, 32).
private struct SettingsSegmentedControl<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var selection: Value
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.0) { option in
                Button {
                    GampetooHaptics.selection()
                    withAnimation(.interpolatingSpring(stiffness: 380, damping: 32)) { selection = option.0 }
                } label: {
                    Text(option.1)
                        .font(GampetooFont.font(size: 12, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background {
                            if selection == option.0 {
                                Capsule()
                                    .fill(Color.white.opacity(0.15))
                                    .matchedGeometryEffect(id: "highlight", in: namespace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .frame(width: 160, height: 36)
        .gampetooGlassChip(cornerRadius: 18)
    }
}
