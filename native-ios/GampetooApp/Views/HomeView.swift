import SwiftUI
import GampetooCore

public struct HomeView: View {
    @Environment(GampetooStore.self) private var store
    public let onOpenWorkout: () -> Void
    public let onOpenMenu: () -> Void

    private var username: String { store.currentUsername ?? "" }

    private var displayName: String {
        _ = store.revision
        return store.kvStore.get(SyncKeys.scoped(SyncKeys.userName, username: username)) ?? username
    }

    private var userGender: Gender? {
        _ = store.revision
        guard let raw = store.kvStore.get(SyncKeys.scoped(SyncKeys.userGender, username: username)) else { return nil }
        return Gender(rawValue: raw)
    }

    private var calendarPreference: CalendarPreference {
        _ = store.revision
        let raw = store.kvStore.get(SyncKeys.scoped(SyncKeys.calendarPreference, username: username))
        return raw == "gregorian" ? .gregorian : .jalali
    }

    public var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                GampetooHeader(
                    userName: displayName,
                    gender: userGender,
                    isSyncing: store.isSyncing,
                    onMenuTap: onOpenMenu
                )

                if !store.programEngine.hasStartDate(username: username) {
                    GampetooHeroCard(
                        title: "شروع کن",
                        emoji: "🗓",
                        iconName: nil,
                        status: "هنوز برنامه‌ای تنظیم نشده",
                        description: "برای شروع، از وب یا تنظیمات برنامه یک چرخه تمرینی بساز و همگام‌سازی کن.",
                        onTap: onOpenMenu
                    )
                    .padding(.horizontal, 20)
                } else {
                    configuredHomeContent
                }
            }
            .padding(.bottom, 128)
        }
        .refreshable {
            await store.syncNow()
        }
    }

    @ViewBuilder
    private var configuredHomeContent: some View {
        let today = Date()
        let started = store.programEngine.hasProgramStarted(username: username, date: today)
        let daysUntil = store.programEngine.daysUntilStart(username: username, date: today)
        let todayDay = store.programEngine.programDay(username: username, date: today)
        let resolved = store.todaysWorkout
        let isWorkout = todayDay.activity == .workout

        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: today) ?? today
        let tomorrowStarted = store.programEngine.hasProgramStarted(username: username, date: tomorrow)
        let tomorrowDay = store.programEngine.programDay(username: username, date: tomorrow)
        let isTomorrowWorkout = tomorrowDay.activity == .workout

        let heroIcon: String? = !started
            ? nil
            : (isWorkout
                ? CharacterIcons.workoutIconName(workoutType: todayDay.workoutId, gender: userGender)
                : CharacterIcons.walkIconName(gender: userGender))

        let heroStatus: String = !started
            ? "برنامه امروز شروع نشده"
            : (isWorkout ? (resolved?.title ?? todayDay.title) : "روز استراحت و پیاده‌روی")

        let heroDescription: String? = !started
            ? (daysUntil == 1 ? "شروع برنامه از فردا" : "شروع برنامه تا \(DateUtility.toPersianDigits("\(daysUntil)")) روز دیگر")
            : nil

        VStack(spacing: 16) {
            GampetooHeroCard(
                title: DateUtility.formatFullDate(today, preference: calendarPreference),
                emoji: !started ? "🗓" : (isWorkout ? "🏋️" : "🚶"),
                iconName: heroIcon,
                status: heroStatus,
                description: heroDescription,
                onTap: onOpenWorkout
            )

            if started {
                HStack(spacing: 14) {
                    GampetooInfoCard(
                        systemImage: isTomorrowWorkout ? "dumbbell.fill" : "figure.walk",
                        title: "برنامه فردا",
                        value: !tomorrowStarted
                            ? "بدون برنامه"
                            : (isTomorrowWorkout ? tomorrowDay.title : "روز استراحت")
                    )

                    let done = resolved?.completed ?? false
                    GampetooInfoCard(
                        systemImage: done ? "checkmark.seal.fill" : "clock.fill",
                        title: "وضعیت امروز",
                        value: done ? "انجام شد" : "در انتظار انجام",
                        accentColor: done ? GampetooColors.avocadoLime : GampetooColors.avocadoYellow
                    )
                }
            }

            todayCompactStrip
        }
        .padding(.horizontal, 20)
    }

    private var todayCompactStrip: some View {
        HStack(spacing: 10) {
            metricTile(
                icon: "flame.fill",
                iconColor: GampetooColors.avocadoYellow,
                label: "کالری",
                value: DateUtility.toPersianDigits("\(store.todaysCalories)"),
                sub: store.calorieTarget.map { "/ \(DateUtility.toPersianDigits("\($0)"))" } ?? "kcal"
            )
            metricTile(
                icon: "bolt.fill",
                iconColor: GampetooColors.proteinReached,
                label: "پروتئین",
                value: DateUtility.toPersianDigits("\(store.todaysProtein)"),
                sub: "گرم"
            )
            Button {
                GampetooHaptics.light()
                store.logWater(1)
            } label: {
                metricTile(
                    icon: "drop.fill",
                    iconColor: .cyan,
                    label: "آب (+۱)",
                    value: DateUtility.toPersianDigits("\(store.todaysWaterGlasses)"),
                    sub: "/ \(DateUtility.toPersianDigits("\(store.waterGoal)"))"
                )
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .gampetooGlassPanel(cornerRadius: 24)
    }

    private func metricTile(icon: String, iconColor: Color, label: String, value: String, sub: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(iconColor)
            Text(value)
                .font(GampetooFont.font(size: 18, weight: .bold))
                .foregroundStyle(.white)
            Text("\(label) \(sub)")
                .font(GampetooFont.font(size: 11, weight: .regular))
                .foregroundStyle(Color.white.opacity(0.70))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .gampetooGlassChip(cornerRadius: 16)
    }
}
