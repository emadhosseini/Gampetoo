import Foundation
import Observation
import SwiftUI
import UIKit
import UserNotifications
import GampetooCore

#if canImport(ActivityKit)
import ActivityKit
#endif

/// Owns the between-sets rest countdown. Native port of `src/native/restTimerStore.ts` plus the rest logic in
/// `ExerciseSetLogger.tsx` (start on set confirm, cancel, finish haptic) and the iOS side effects from
/// `nativeBridge.ts` / `notifications.ts` (Live Activity, local notification, Watch context).
///
/// Usage (composition by the lead):
/// ```swift
/// @State private var rest = RestTimerController.shared   // or inject via .environment
/// rest.start(exerciseId: ex.id, exerciseName: ex.name, seconds: settings.restSeconds,
///            context: .init(workoutTitle: title, completedSets: done, totalSets: total,
///                           completedExercises: 2, totalExercises: 6))
/// rest.add(30); rest.skip()
/// ```
/// - The countdown is derived from a wall-clock `endAt` (epoch ms), never from decremented counters, so it is
///   correct after backgrounding / lock. Call `refresh()` on `scenePhase == .active` (the controller also
///   does so itself via `UIApplication.didBecomeActiveNotification`).
/// - `restSeconds <= 0` => `start` is a no-op returning false (web: only starts when `restSeconds > 0`).
/// - Persisted state (App Group `group.com.gampetoo.app`, `UserDefaults` key `gampetoo_rest_timer_v1`) is the JSON of
///   `ActiveRestTimer` = `{ exerciseId?, exerciseName, endAt (epoch ms), totalSeconds }`, identical to the web store payload,
///   so a future widget / Watch target can read it. The Live Activity uses `GampetooRestTimerAttributes`; the local
///   notification uses `GampetooLiveActivityBridge` (id `gampetoo_ios_rest_done`); Watch gets `restEndAtUnix`
///   (seconds), `restTotalSeconds`, `restExerciseName` through `GampetooWatchSessionManager.updateRestTimer`.
@MainActor
@Observable
public final class RestTimerController {
    public static let shared = RestTimerController()

    /// App Group key holding the JSON-encoded `ActiveRestTimer` (nil/removed when no timer runs).
    public static let appGroupStateKey = "gampetoo_rest_timer_v1"
    public static let defaultAddSeconds = 30

    /// Snapshot of workout progress shown on the Live Activity.
    public struct LiveContext: Sendable, Equatable {
        public var workoutTitle: String
        public var completedSets: Int
        public var totalSets: Int
        public var completedExercises: Int
        public var totalExercises: Int
        public init(workoutTitle: String = "تمرین امروز", completedSets: Int = 0, totalSets: Int = 0,
                    completedExercises: Int = 0, totalExercises: Int = 0) {
            self.workoutTitle = workoutTitle
            self.completedSets = completedSets
            self.totalSets = totalSets
            self.completedExercises = completedExercises
            self.totalExercises = totalExercises
        }
    }

    /// The running timer, or nil. Observable: views re-render on start/add/skip/finish.
    public private(set) var active: ActiveRestTimer?
    /// Bumped each time a timer finishes naturally (observe for UI reactions).
    public private(set) var finishedCount = 0
    /// Mirrors web `restTimerAlert` notification pref (default on).
    public var notificationsEnabled = true
    /// Called on natural completion (after haptic).
    @ObservationIgnored public var onFinished: (() -> Void)?

    @ObservationIgnored private var liveContext = LiveContext()
    @ObservationIgnored private var tickTask: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var observingActions = false

    private static var defaults: UserDefaults {
        UserDefaults(suiteName: GampetooLiveActivityBridge.appGroupId) ?? .standard
    }

    public init() {
        if let data = Self.defaults.data(forKey: Self.appGroupStateKey),
           let t = try? JSONDecoder().decode(ActiveRestTimer.self, from: data), t.ifActive() != nil {
            active = t
            startTicking()
        }
        observers.append(NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in Task { @MainActor in self?.refresh() } })
    }

    // MARK: Queries

    /// Seconds remaining at `now` (nil when idle). `getActiveRestTimer` + ceil semantics.
    public func secondsLeft(now: Date = Date()) -> Int? { active?.ifActive(now: now).map { $0.secondsLeft(now: now) } }

    /// Active timer if it should show for `exerciseId` (`!exerciseId || same id`).
    public func timer(forExercise exerciseId: String, now: Date = Date()) -> ActiveRestTimer? {
        guard let t = active?.ifActive(now: now), t.applies(toExercise: exerciseId) else { return nil }
        return t
    }

    /// Fraction elapsed 0...1 (for progress UIs).
    public func progress(now: Date = Date()) -> Double {
        guard let t = active, t.totalSeconds > 0 else { return 0 }
        let left = max(0, t.endAt - ActiveRestTimer.nowMs(now)) / 1000
        return min(1, max(0, 1 - left / Double(t.totalSeconds)))
    }

    // MARK: Commands

    /// Starts (replacing any running timer). Returns false if `seconds <= 0`.
    @discardableResult
    public func start(exerciseId: String?, exerciseName: String, seconds: Int, context: LiveContext? = nil) -> Bool {
        guard seconds > 0 else { return false }
        if let context { liveContext = context }
        let t = ActiveRestTimer(exerciseId: exerciseId, exerciseName: exerciseName,
                                endAt: ActiveRestTimer.nowMs() + Double(seconds) * 1000, totalSeconds: seconds)
        apply(t, scheduleSideEffects: true)
        return true
    }

    /// `+30s` (or any delta). Extends the running timer; a negative delta that would end it ends it.
    public func add(_ seconds: Int = RestTimerController.defaultAddSeconds) {
        guard let t = active?.ifActive() else { return }
        GampetooHaptics.light()
        if let next = t.adjusted(bySeconds: seconds) {
            apply(next, scheduleSideEffects: true)
        } else {
            skip(haptic: false)
        }
    }

    /// Cancel/skip (web `handleCancelRest`): stops the timer, clears notification, Live Activity leaves resting state.
    public func skip(haptic: Bool = true) {
        if haptic { GampetooHaptics.light() }
        clear(updateLiveActivity: true)
    }

    /// Ends everything including the Live Activity itself (e.g. workout completed — web `endRestLiveActivity`).
    public func endAll() {
        clear(updateLiveActivity: false)
        endLiveActivity()
    }

    /// Adopt a timer coming from the Watch / Live Activity intent (`syncRestTimer`: `restEndAtUnix` in seconds; 0 clears).
    public func syncFromExternal(restEndAtUnix: Double, restTotalSeconds: Int, exerciseName: String, exerciseId: String? = nil) {
        guard restEndAtUnix * 1000 > ActiveRestTimer.nowMs() else {
            if active != nil { clear(updateLiveActivity: false, notifyWatch: false) }
            return
        }
        let t = ActiveRestTimer(exerciseId: exerciseId ?? active?.exerciseId,
                                exerciseName: exerciseName.isEmpty ? (active?.exerciseName ?? "") : exerciseName,
                                endAt: restEndAtUnix * 1000, totalSeconds: max(1, restTotalSeconds))
        guard t != active else { return }
        apply(t, scheduleSideEffects: true, notifyWatch: false)
    }

    /// Opt-in: process `syncRestTimer` actions enqueued by Live Activity intents in the App Group queue.
    /// NOTE: this drains the shared pending-action queue; other action types are ignored.
    public func startObservingLiveActivityActions() {
        guard !observingActions else { return }
        observingActions = true
        observers.append(NotificationCenter.default.addObserver(
            forName: .gampetooLiveActivityAction, object: nil, queue: .main
        ) { [weak self] _ in Task { @MainActor in self?.drainLiveActivityActions() } })
        drainLiveActivityActions()
    }

    /// Re-evaluate against the wall clock (finishes if rest ended while backgrounded).
    public func refresh() {
        guard let t = active else { return }
        if t.ifActive() == nil { finish() }
    }

    // MARK: Internals

    private func apply(_ t: ActiveRestTimer, scheduleSideEffects: Bool, notifyWatch: Bool = true) {
        active = t
        persist()
        startTicking()
        guard scheduleSideEffects else { return }
        if notificationsEnabled {
            Task { await Self.ensureNotificationPermission(); GampetooLiveActivityBridge.scheduleRestNotification(endDate: t.endDate, exerciseName: t.exerciseName) }
        }
        updateLiveActivity(resting: true, timer: t)
        if notifyWatch {
            GampetooWatchSessionManager.shared.updateRestTimer(endAtUnix: t.endAt / 1000, totalSeconds: t.totalSeconds, exerciseName: t.exerciseName)
        }
    }

    private func clear(updateLiveActivity update: Bool, notifyWatch: Bool = true) {
        let name = active?.exerciseName ?? ""
        active = nil
        tickTask?.cancel(); tickTask = nil
        Self.defaults.removeObject(forKey: Self.appGroupStateKey)
        GampetooLiveActivityBridge.cancelRestNotification()
        if update { updateLiveActivity(resting: false, timer: nil, exerciseName: name) }
        if notifyWatch { GampetooWatchSessionManager.shared.updateRestTimer(endAtUnix: nil, totalSeconds: 0, exerciseName: "") }
    }

    private func finish() {
        clear(updateLiveActivity: true)
        GampetooHaptics.success()
        finishedCount += 1
        onFinished?()
    }

    private func persist() {
        if let t = active, let data = try? JSONEncoder().encode(t) {
            Self.defaults.set(data, forKey: Self.appGroupStateKey)
        }
    }

    private func startTicking() {
        tickTask?.cancel()
        tickTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard let self, !Task.isCancelled else { return }
                self.refresh()
            }
        }
    }

    private func drainLiveActivityActions() {
        for action in GampetooLiveActivityBridge.drainPendingActions() where (action["type"] as? String) == "syncRestTimer" {
            let end = (action["restEndAtUnix"] as? Double) ?? (action["restEndAtUnix"] as? NSNumber)?.doubleValue ?? 0
            let total = (action["restTotalSeconds"] as? Int) ?? (action["restTotalSeconds"] as? NSNumber)?.intValue ?? 0
            syncFromExternal(restEndAtUnix: end, restTotalSeconds: total, exerciseName: (action["exerciseName"] as? String) ?? "")
        }
    }

    private static func ensureNotificationPermission() async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        if settings.authorizationStatus == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
        }
    }

    // MARK: Live Activity

    private func updateLiveActivity(resting: Bool, timer: ActiveRestTimer?, exerciseName: String? = nil) {
        #if canImport(ActivityKit)
        guard #available(iOS 16.2, *), ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let ctx = liveContext
        let state = GampetooRestTimerAttributes.ContentState(
            workoutTitle: ctx.workoutTitle,
            exerciseName: timer?.exerciseName ?? exerciseName ?? "",
            completedSets: ctx.completedSets, totalSets: ctx.totalSets,
            completedExercises: ctx.completedExercises, totalExercises: ctx.totalExercises,
            isResting: resting,
            endAt: resting ? (timer?.endDate ?? Date()) : Date(),
            totalSeconds: resting ? (timer?.totalSeconds ?? 0) : 0
        )
        let content = ActivityContent(state: state, staleDate: (resting ? state.endAt : Date()).addingTimeInterval(7200))
        Task {
            if let existing = Activity<GampetooRestTimerAttributes>.activities.first {
                await existing.update(content)
            } else if resting {
                // Without a Widget extension target this may throw / render nothing: never fatal.
                _ = try? Activity.request(attributes: GampetooRestTimerAttributes(), content: content, pushType: nil)
            }
        }
        #endif
    }

    private func endLiveActivity() {
        #if canImport(ActivityKit)
        guard #available(iOS 16.2, *) else { return }
        Task {
            for a in Activity<GampetooRestTimerAttributes>.activities { await a.end(nil, dismissalPolicy: .immediate) }
        }
        #endif
    }
}

// MARK: - Banner (ExerciseSetLogger.tsx rest banner)

/// `glass-chip` row: `⏱ استراحت: ۰:۴۵` in avocado-yellow + 24pt circular cancel button.
/// Web: `mb-3 glass-chip flex items-center justify-between gap-2 rounded-xl px-3 py-2 text-sm font-semibold text-avocado-yellow`
/// (radius 12, padding 12x8, 14pt bold, Timer icon 14, gap 8; X button 24x24 `bg-white/10` icon 12 `text-white/80`).
///
/// Init: `RestTimerBannerView(controller: .shared, exerciseId: ex.id, showsAddButton: false)`. It renders nothing when
/// no timer applies to `exerciseId` (pass nil to show for any exercise). `showsAddButton` adds a `+۳۰` pill
/// (not in the web banner; web exposes +30 only via the Live Activity) — default off for web parity. The caller adds the 12pt bottom margin.
public struct RestTimerBannerView: View {
    let controller: RestTimerController
    let exerciseId: String?
    let showsAddButton: Bool

    public init(controller: RestTimerController = .shared, exerciseId: String? = nil, showsAddButton: Bool = false) {
        self.controller = controller
        self.exerciseId = exerciseId
        self.showsAddButton = showsAddButton
    }

    public var body: some View {
        let timer = exerciseId.map { controller.timer(forExercise: $0) } ?? controller.active?.ifActive()
        if let timer {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                HStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "timer").font(.system(size: 14, weight: .semibold))
                        Text("استراحت: \(DateUtility.toPersianDigits(ActiveRestTimer.formatMMSS(timer.secondsLeft(now: ctx.date))))")
                            .font(GampetooFont.font(size: 14, weight: .bold))
                            .monospacedDigit()
                    }
                    Spacer(minLength: 8)
                    if showsAddButton {
                        Button { controller.add(30) } label: {
                            Text("+۳۰")
                                .font(GampetooFont.font(size: 12, weight: .bold))
                                .foregroundStyle(Color.white.opacity(0.8))
                                .padding(.horizontal, 8).frame(height: 24)
                                .background(Capsule().fill(Color.white.opacity(0.10)))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("افزایش زمان استراحت")
                    }
                    Button { controller.skip() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.8))
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(Color.white.opacity(0.10)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("لغو تایمر استراحت")
                }
                .foregroundStyle(GampetooColors.avocadoYellow)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .gampetooGlassChip(cornerRadius: 12)
            }
            .transition(.opacity)
        }
    }
}
