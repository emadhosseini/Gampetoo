import SwiftUI
import UIKit
import GampetooCore

/// Port of `src/components/ExerciseSetLogger.tsx` — the drawer under an exercise card.
///
/// Reads/writes `ExerciseSetLogEngine` (`emad-exercise-set-log`) directly and calls
/// `store.notifyMutation(baseKey:)` after every write. The rest timer itself is NOT owned here:
/// the host passes `restSecondsLeft` (nil hides the chip) and handles `onCancelRest`; when a set is
/// confirmed `onSetLogged(exercise, set, completedSets, totalSets)` fires (after the medium haptic)
/// so the host can start rest / Live Activity / Watch sync.
///
/// Init: `ExerciseSetLoggerView(exercise:restSecondsLeft:onCancelRest:onSetLogged:onShowDescription:onShowChart:)`
/// — all but `exercise` optional. `onShowDescription`/`onShowChart` should present overlays at the
/// screen root (see `ExerciseOverlayHost`); the logger has no modal state of its own.
struct ExerciseSetLoggerView: View {
    let exercise: Exercise
    var restSecondsLeft: Int?
    var onCancelRest: () -> Void
    var onSetLogged: (Exercise, SetEntry, Int, Int) -> Void
    var onShowDescription: (Exercise) -> Void
    var onShowChart: (Exercise) -> Void

    @Environment(GampetooStore.self) private var store
    @State private var sets: [SetEntry] = []
    @State private var loaded = false

    init(
        exercise: Exercise,
        restSecondsLeft: Int? = nil,
        onCancelRest: @escaping () -> Void = {},
        onSetLogged: @escaping (Exercise, SetEntry, Int, Int) -> Void = { _, _, _, _ in },
        onShowDescription: @escaping (Exercise) -> Void = { _ in },
        onShowChart: @escaping (Exercise) -> Void = { _ in }
    ) {
        self.exercise = exercise
        self.restSecondsLeft = restSecondsLeft
        self.onCancelRest = onCancelRest
        self.onSetLogged = onSetLogged
        self.onShowDescription = onShowDescription
        self.onShowChart = onShowChart
    }

    private var username: String { store.currentUsername ?? "" }
    private var engine: ExerciseSetLogEngine { ExerciseSetLogEngine(store: store.kvStore) }
    private var unit: ExerciseUnit { exercise.unit ?? .reps }
    private var isDuration: Bool { unit != .reps }
    private var repsLabel: String { ExerciseSetFormat.repsLabel(unit) }
    private var hasDescription: Bool { !(exercise.description ?? "").isEmpty }

    private func gridColumns<A: View, B: View, C: View, D: View, E: View>(
        _ a: A, _ b: B, _ c: C, _ d: D, _ e: E
    ) -> some View {
        // grid-cols-[24px_1fr_1fr_36px_28px] gap-2
        HStack(spacing: 8) {
            a.frame(width: 24)
            b.frame(maxWidth: .infinity)
            c.frame(maxWidth: .infinity)
            d.frame(width: 36)
            e.frame(width: 28, alignment: .leading)
        }
    }

    var body: some View {
        let pastSessions = engine.getPastSessions(exercise.id, limit: 10, username: username)
        let pr = isDuration
            ? engine.getPersonalRecordByDuration(exercise.id, username: username)
            : engine.getPersonalRecord(exercise.id, username: username)

        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 0) {
                header
                if let left = restSecondsLeft { restChip(left) }
                if !sets.isEmpty { columnHeader }
                VStack(spacing: 8) {
                    ForEach(Array(sets.enumerated()), id: \.element.id) { index, set in
                        setRow(index: index, set: set)
                    }
                }
                addButton
            }

            if let pr { prChip(pr) }
            if !pastSessions.isEmpty { history(pastSessions) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // mt-4 space-y-4 border-t border-white/10 pt-4
        .padding(.top, 16)
        .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.10)).frame(height: 1) }
        .padding(.top, 16)
        .onAppear { loadIfNeeded() }
        .onChange(of: store.revision) { _, _ in
            // Keep in sync when the Watch (or another surface) edits today's sets.
            let latest = engine.getTodaysSets(exercise.id, username: username)
            if !latest.isEmpty, latest != sets { sets = latest }
        }
    }

    private func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        let before = engine.getTodaysSets(exercise.id, username: username)
        sets = engine.ensureTodaysSets(
            exercise.id, defaultSets: exercise.sets, defaultReps: exercise.reps,
            repsPerSet: exercise.repsPerSet, username: username)
        if before.isEmpty && !sets.isEmpty { store.notifyMutation(baseKey: SyncKeys.exerciseSetLog) }
    }

    // MARK: Header

    private var header: some View {
        HStack {
            Text("ثبت ست‌های امروز")
                .font(GampetooFont.font(size: 14, weight: .semibold))
                .foregroundStyle(.white)
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                if hasDescription {
                    circleButton(system: "book.closed", label: "توضیح حرکت") { onShowDescription(exercise) }
                }
                circleButton(system: "chart.bar", label: "نمودار پیشرفت") { onShowChart(exercise) }
            }
        }
        .padding(.bottom, 8)
    }

    private func circleButton(system: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: system)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .gampetooGlassChip(cornerRadius: 16)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func restChip(_ left: Int) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "timer").font(.system(size: 14, weight: .medium))
                Text("استراحت: \(DateUtility.toPersianDigits(ExerciseSetFormat.formatMMSS(left)))")
            }
            Spacer(minLength: 0)
            Button {
                GampetooHaptics.light()
                onCancelRest()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Color.white.opacity(0.10)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("لغو تایمر استراحت")
        }
        .font(GampetooFont.font(size: 14, weight: .semibold))
        .foregroundStyle(GampetooColors.avocadoYellow)
        .padding(.horizontal, 12).padding(.vertical, 8)
        .gampetooGlassChip(cornerRadius: 12)
        .padding(.bottom, 12)
    }

    private var columnHeader: some View {
        gridColumns(
            Text("ست"), Text("وزنه (kg)"), Text(repsLabel), Text("تایید"), Text("")
        )
        .font(GampetooFont.font(size: 12))
        .foregroundStyle(.white.opacity(0.5))
        .lineLimit(1)
        .padding(.horizontal, 4)
        .padding(.bottom, 8)
    }

    // MARK: Row

    private func setRow(index: Int, set: SetEntry) -> some View {
        gridColumns(
            Text(ExerciseSetFormat.fa(index + 1))
                .font(GampetooFont.font(size: 14, weight: .medium))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .center),
            NumberStepper(value: set.weight, step: ExerciseSetFormat.weightStep, disabled: set.confirmed) { v in
                update(set.id, weight: v, reps: nil)
            },
            NumberStepper(value: Double(set.reps), step: Double(ExerciseSetFormat.repsStep(unit)), disabled: set.confirmed) { v in
                update(set.id, weight: nil, reps: Int(v.rounded()))
            },
            confirmButton(index: index, set: set),
            // Deleting stays available even after confirming.
            Button { remove(set.id) } label: {
                Image(systemName: "trash")
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(0.4))
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .frame(width: 32, alignment: .leading)
            .accessibilityLabel("حذف ست \(ExerciseSetFormat.fa(index + 1))")
        )
        .padding(8)
        .gampetooGlassChip(cornerRadius: 12)
        .opacity(set.confirmed ? 0.6 : 1)
    }

    private func confirmButton(index: Int, set: SetEntry) -> some View {
        Button { confirm(set.id) } label: {
            Image(systemName: "checkmark")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(set.confirmed ? GampetooColors.avocadoLime : .white)
                .frame(width: 32, height: 32)
                .background {
                    if set.confirmed {
                        Circle().fill(GampetooColors.avocadoLime.opacity(0.20))
                    } else {
                        Color.clear.gampetooGlassAction(cornerRadius: 16)
                    }
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(set.confirmed)
        .frame(width: 36)
        .accessibilityLabel("تایید ست \(ExerciseSetFormat.fa(index + 1))")
    }

    private var addButton: some View {
        Button { add() } label: {
            HStack(spacing: 6) {
                Image(systemName: "plus").font(.system(size: 14, weight: .medium))
                Text("افزودن ست جدید").font(GampetooFont.font(size: 12, weight: .medium))
            }
            .foregroundStyle(.white.opacity(0.7))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, 8)
    }

    // MARK: PR + history

    private func prChip(_ pr: PersonalRecord) -> some View {
        let date = DateUtility.formatShortDate(
            pr.date, preference: store.nutritionEngine.getCalendarPreference(username: username))
        return Text("🏆 رکورد شخصی (PR): \(ExerciseSetFormat.prValue(pr, unit: unit)) (ثبت‌شده در \(date))")
            .font(GampetooFont.font(size: 12, weight: .bold))
            .foregroundStyle(GampetooColors.avocadoYellow)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .gampetooGlassChip(cornerRadius: 100)
    }

    private func history(_ sessions: [PastSession]) -> some View {
        let pref = store.nutritionEngine.getCalendarPreference(username: username)
        return VStack(alignment: .leading, spacing: 8) {
            Text("تاریخچه جلسات قبلی")
                .font(GampetooFont.font(size: 14, weight: .semibold))
                .foregroundStyle(.white)
            // max-h-40 overflow-y-auto
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 8) {
                    ForEach(Array(sessions.enumerated()), id: \.element.date) { index, session in
                        (Text("\(index == 0 ? "جلسه قبل" : "جلسه قبل‌تر") (\(DateUtility.formatShortDate(session.date, preference: pref))): ")
                            .foregroundColor(.white.opacity(0.6))
                         + Text(ExerciseSetFormat.historyLine(session, unit: unit)).foregroundColor(.white))
                            .font(GampetooFont.font(size: 12))
                            .lineSpacing(6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                            .gampetooGlassChip(cornerRadius: 12)
                    }
                }
            }
            .frame(maxHeight: 160)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Mutations

    private func commit(_ updated: [SetEntry]) {
        sets = updated
        store.notifyMutation(baseKey: SyncKeys.exerciseSetLog)
    }

    private func add() { commit(engine.addSet(exercise.id, username: username)) }

    private func update(_ id: String, weight: Double?, reps: Int?) {
        commit(engine.updateSet(exercise.id, setId: id, weight: weight, reps: reps, username: username))
    }

    private func remove(_ id: String) { commit(engine.removeSet(exercise.id, setId: id, username: username)) }

    private func confirm(_ id: String) {
        let updated = engine.confirmSet(exercise.id, setId: id, username: username)
        commit(updated)
        GampetooHaptics.medium()
        if let set = updated.first(where: { $0.id == id }) {
            onSetLogged(exercise, set, updated.filter(\.confirmed).count, updated.count)
        }
    }
}

// MARK: - NumberStepper (± buttons around a decimal field; `.selector-pill rounded-lg p-1`)

private struct NumberStepper: View {
    let value: Double
    let step: Double
    let disabled: Bool
    let onChange: (Double) -> Void

    var body: some View {
        HStack(spacing: 0) {
            stepButton(system: "minus", label: "کم کردن") { onChange(max(0, value - step)) }
            DecimalField(value: value, disabled: disabled, onChange: onChange)
            stepButton(system: "plus", label: "زیاد کردن") { onChange(value + step) }
        }
        .padding(4)
        .gampetooSelectorPill(cornerRadius: 8)
    }

    private func stepButton(system: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: system)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1)
        .accessibilityLabel(label)
    }
}

/// `DecimalNumberInput`: draft string while focused (so "1." / empty never snap to 0 mid-typing),
/// accepts Persian/Arabic digits and `٫`, selects all on focus, commits on blur.
private struct DecimalField: View {
    let value: Double
    let disabled: Bool
    let onChange: (Double) -> Void

    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("", text: Binding(
            get: { focused ? draft : ExerciseSetFormat.plain(value) },
            set: { text in
                draft = text
                if let parsed = ExerciseSetFormat.parseLocalizedNumber(text) {
                    onChange(parsed)
                } else if text.trimmingCharacters(in: .whitespaces).isEmpty {
                    onChange(0)
                }
            }))
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.center)
            .font(GampetooFont.font(size: 14))
            .foregroundStyle(.white)
            .tint(.white)
            .focused($focused)
            .disabled(disabled)
            .opacity(disabled ? 0.7 : 1)
            .frame(maxWidth: .infinity)
            .onChange(of: focused) { _, isFocused in
                if isFocused {
                    draft = ExerciseSetFormat.plain(value)
                    DispatchQueue.main.async {
                        UIApplication.shared.sendAction(#selector(UIResponder.selectAll(_:)), to: nil, from: nil, for: nil)
                    }
                } else if let parsed = ExerciseSetFormat.parseLocalizedNumber(draft) {
                    onChange(parsed)
                }
            }
            .toolbar {
                if focused {
                    ToolbarItemGroup(placement: .keyboard) {
                        Spacer()
                        Button("تمام") { focused = false }
                    }
                }
            }
    }
}
