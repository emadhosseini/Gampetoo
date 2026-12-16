import SwiftUI
import GampetooCore

public struct HomeView: View {
    @Environment(GampetooStore.self) private var store
    public let onOpenProgram: () -> Void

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
            VStack(spacing: 0) {
                GampetooHeader(userName: displayName)

                VStack(spacing: 16) {
                    if !store.programEngine.hasStartDate(username: username) {
                        GampetooHeroCard(
                            title: "شروع کن",
                            emoji: "🗓",
                            iconName: nil,
                            status: "برنامه روزانه تمرینی رو انتخاب کنید",
                            description: nil,
                            onTap: onOpenProgram
                        )
                    } else {
                        configuredHomeContent
                    }
                }
                .padding(.horizontal, 24)
            }
            .padding(.bottom, 144)
        }
        .scrollIndicators(.hidden)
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
            ? "امروز برنامه‌ای نداری"
            : (isWorkout ? (resolved?.title ?? todayDay.title) : "روز استراحت")

        let heroDescription: String? = !started
            ? (daysUntil == 1
                ? "اولین برنامه فردا شروع می‌شه"
                : "اولین برنامه از \(DateUtility.toPersianDigits("\(daysUntil)")) روز دیگه شروع می‌شه")
            : nil

        let tomorrowValue = !tomorrowStarted
            ? "فردا برنامه‌ای نداری\nاستراحت و پیاده روی کن"
            : (isTomorrowWorkout ? tomorrowDay.title : "استراحت")
        let tomorrowCard = GampetooInfoCard(
            systemImage: (tomorrowStarted && isTomorrowWorkout) ? "dumbbell.fill" : "figure.walk",
            title: "برنامه فردا",
            value: tomorrowValue
        )

        GampetooHeroCard(
            title: DateUtility.formatFullDate(today, preference: calendarPreference),
            emoji: !started ? "🗓" : (isWorkout ? "🏋️" : "🚶"),
            iconName: heroIcon,
            status: heroStatus,
            description: heroDescription,
            onTap: nil
        )

        if started {
            // RTL: first child sits on the right, matching the web's grid-cols-2.
            HStack(alignment: .top, spacing: 16) {
                GampetooInfoCard(
                    systemImage: "list.clipboard",
                    title: "وضعیت برنامه امروز",
                    value: (resolved?.completed ?? false) ? "انجام شده ✅" : "انجام نشده"
                )
                tomorrowCard
            }
            .fixedSize(horizontal: false, vertical: true)
        } else {
            tomorrowCard
        }
    }
}
