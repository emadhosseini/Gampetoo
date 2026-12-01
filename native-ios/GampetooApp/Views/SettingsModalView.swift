import SwiftUI
import GampetooCore

/// Full native Settings screen matching `src/components/settings/SettingsSidebar.tsx`.
public struct SettingsModalView: View {
    @Environment(GampetooStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var calendar: CalendarPreference = .jalali
    @State private var weekStart: String = "monday"
    @State private var calorieMode: CalorieTrackingMode = .perMeal
    @State private var restSeconds: Int = 90
    @State private var hideWorkoutMealsOnRestDays: Bool = false

    @State private var savedBanner = false
    @State private var syncFeedback: String?
    @State private var watchConnected = false
    @State private var watchPaired = false
    @State private var healthStatus: String?

    private var username: String { store.currentUsername ?? "" }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // Main Preferences
                    VStack(spacing: 0) {
                        settingsRow(label: "تقویم") {
                            Picker("تقویم", selection: $calendar) {
                                Text("شمسی").tag(CalendarPreference.jalali)
                                Text("میلادی").tag(CalendarPreference.gregorian)
                            }
                            .pickerStyle(.segmented)
                            .frame(width: 155)
                        }

                        Divider().background(Color.white.opacity(0.10))

                        settingsRow(label: "شروع هفته") {
                            Picker("شروع هفته", selection: $weekStart) {
                                Text("شنبه").tag("saturday")
                                Text("دوشنبه").tag("monday")
                            }
                            .pickerStyle(.segmented)
                            .frame(width: 155)
                        }

                        Divider().background(Color.white.opacity(0.10))

                        settingsRow(label: "روش ثبت کالری") {
                            Picker("روش ثبت کالری", selection: $calorieMode) {
                                Text("وعده‌ای").tag(CalorieTrackingMode.perMeal)
                                Text("روزانه").tag(CalorieTrackingMode.daily)
                            }
                            .pickerStyle(.segmented)
                            .frame(width: 155)
                        }

                        Divider().background(Color.white.opacity(0.10))

                        settingsRow(label: "استراحت بین ست‌ها") {
                            HStack(spacing: 8) {
                                Button("−۱۵") {
                                    GampetooHaptics.selection()
                                    restSeconds = max(15, restSeconds - 15)
                                }
                                .frame(width: 38, height: 32)
                                .gampetooGlassChip(cornerRadius: 10)

                                Text("\(DateUtility.toPersianDigits("\(restSeconds)")) ث")
                                    .font(GampetooFont.font(size: 13.5, weight: .bold))
                                    .frame(minWidth: 48)

                                Button("+۱۵") {
                                    GampetooHaptics.selection()
                                    restSeconds = min(300, restSeconds + 15)
                                }
                                .frame(width: 38, height: 32)
                                .gampetooGlassChip(cornerRadius: 10)
                            }
                            .foregroundStyle(.white)
                        }

                        Divider().background(Color.white.opacity(0.10))

                        Toggle(isOn: $hideWorkoutMealsOnRestDays) {
                            Text("مخفی کردن وعده‌های تمرین در روز استراحت")
                                .font(GampetooFont.font(size: 13.5, weight: .medium))
                                .foregroundStyle(.white)
                        }
                        .tint(GampetooColors.avocadoLime)
                        .padding(.vertical, 12)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .gampetooGlassPanel(cornerRadius: 24)

                    // Save Button
                    Button {
                        saveChanges()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: savedBanner ? "checkmark.circle.fill" : "square.and.arrow.down")
                            Text(savedBanner ? "ذخیره شد ✅" : "ذخیره تنظیمات")
                                .font(GampetooFont.font(size: 15.5, weight: .bold))
                        }
                        .foregroundStyle(savedBanner ? GampetooColors.avocadoLime : GampetooColors.avocadoYellow)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .gampetooGlassAction(cornerRadius: 18)
                    }
                    .buttonStyle(.plain)

                    // Cloud Sync & Native Integrations
                    VStack(spacing: 12) {
                        Button {
                            Task {
                                GampetooHaptics.light()
                                await store.syncNow()
                                syncFeedback = "همگام‌سازی با سرور انجام شد ✅"
                                GampetooHaptics.success()
                            }
                        } label: {
                            HStack {
                                Image(systemName: "arrow.triangle.2.circlepath")
                                    .foregroundStyle(GampetooColors.avocadoYellow)
                                Text(store.isSyncing ? "در حال همگام‌سازی..." : "همگام‌سازی ابری الان")
                                    .font(GampetooFont.font(size: 14.5, weight: .semibold))
                                    .foregroundStyle(.white)
                                Spacer()
                                if store.isSyncing {
                                    ProgressView().tint(GampetooColors.avocadoYellow)
                                }
                            }
                            .padding(14)
                            .gampetooGlassChip(cornerRadius: 16)
                        }
                        .buttonStyle(.plain)

                        if let syncFeedback {
                            Text(syncFeedback)
                                .font(GampetooFont.font(size: 12.5, weight: .medium))
                                .foregroundStyle(GampetooColors.avocadoLime)
                        }

                        Button {
                            GampetooHaptics.light()
                            GampetooHealthManager.shared.requestAuthorization { ok, err in
                                DispatchQueue.main.async {
                                    healthStatus = ok ? "Apple Health متصل شد ✅" : (err ?? "دسترسی داده نشد")
                                }
                            }
                        } label: {
                            HStack {
                                Image(systemName: "heart.fill")
                                    .foregroundStyle(.pink)
                                Text("اتصال و همگام‌سازی Apple Health")
                                    .font(GampetooFont.font(size: 14.5, weight: .semibold))
                                    .foregroundStyle(.white)
                                Spacer()
                            }
                            .padding(14)
                            .gampetooGlassChip(cornerRadius: 16)
                        }
                        .buttonStyle(.plain)

                        if let healthStatus {
                            Text(healthStatus)
                                .font(GampetooFont.font(size: 12.5, weight: .medium))
                                .foregroundStyle(Color.white.opacity(0.8))
                        }

                        HStack {
                            Image(systemName: "applewatch")
                                .foregroundStyle(.cyan)
                            Text("وضعیت Apple Watch")
                                .font(GampetooFont.font(size: 14, weight: .medium))
                                .foregroundStyle(.white)
                            Spacer()
                            Text(watchConnected ? "متصل" : (watchPaired ? "جفت‌شده" : "متصل نیست"))
                                .font(GampetooFont.font(size: 12.5, weight: .semibold))
                                .foregroundStyle(watchConnected ? GampetooColors.avocadoLime : Color.white.opacity(0.6))
                        }
                        .padding(14)
                        .gampetooGlassChip(cornerRadius: 16)
                    }
                    .padding(16)
                    .gampetooGlassPanel(cornerRadius: 24)

                    // Account Sign Out
                    Button {
                        GampetooHaptics.medium()
                        store.signOut()
                        dismiss()
                    } label: {
                        HStack {
                            Image(systemName: "rectangle.portrait.and.arrow.right")
                            Text("خروج از حساب کاربری")
                                .font(GampetooFont.font(size: 15, weight: .bold))
                        }
                        .foregroundStyle(GampetooColors.proteinUnder)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .gampetooGlassPanel(cornerRadius: 18)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
            }
            .background(GampetooMeshBackground())
            .navigationTitle("تنظیمات")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("بستن") { dismiss() }
                        .foregroundStyle(GampetooColors.avocadoYellow)
                }
            }
        }
        .preferredColorScheme(.dark)
        .environment(\.layoutDirection, .rightToLeft)
        .onAppear {
            loadCurrentSettings()
        }
    }

    private func settingsRow<Control: View>(label: String, @ViewBuilder control: () -> Control) -> some View {
        HStack {
            Text(label)
                .font(GampetooFont.font(size: 14, weight: .medium))
                .foregroundStyle(.white)
            Spacer()
            control()
        }
        .padding(.vertical, 12)
    }

    private func loadCurrentSettings() {
        let app = store.nutritionEngine.getAppSettings(username: username)
        calendar = store.nutritionEngine.getCalendarPreference(username: username)
        weekStart = app.weekStart
        calorieMode = store.nutritionEngine.getCalorieTrackingMode(username: username)
        restSeconds = app.restSeconds
        hideWorkoutMealsOnRestDays = app.hideWorkoutMealsOnRestDays

        let ws = GampetooWatchSessionManager.shared.status()
        watchPaired = (ws["paired"] as? Bool) ?? false
        watchConnected = (ws["reachable"] as? Bool) ?? false
    }

    private func saveChanges() {
        var current = store.nutritionEngine.getAppSettings(username: username)
        current.weekStart = weekStart
        current.restSeconds = restSeconds
        current.hideWorkoutMealsOnRestDays = hideWorkoutMealsOnRestDays
        store.nutritionEngine.saveAppSettings(current, username: username)
        store.nutritionEngine.setCalendarPreference(calendar, username: username)
        store.nutritionEngine.setCalorieTrackingMode(calorieMode, username: username)
        GampetooHaptics.success()
        withAnimation { savedBanner = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            withAnimation { savedBanner = false }
        }
    }
}
