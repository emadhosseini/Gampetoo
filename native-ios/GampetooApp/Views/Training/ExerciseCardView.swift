import SwiftUI
import GampetooCore

/// Port of `src/components/ExerciseCard.tsx` (+ `Toggle.tsx`, `ExerciseNoteButton.tsx` trigger).
///
/// Usage (see `WorkoutPage.tsx` for the surrounding list/superset blocks, not included here):
/// ```swift
/// ExerciseCardView(
///     exercise: ex,                                  // element of ResolvedTodaysWorkout.exercises
///     checked: workout.checkedIds.contains(ex.id),
///     workoutId: workout.workoutType ?? "",
///     variantId: workout.variantId ?? WorkoutVariant.defaultId,
///     expanded: binding(for: ex.id),                 // host owns expansion (web: local useState)
///     nestedInSuperset: false, supersetNextName: nil,
///     onToggleChecked: { /* flip session check state (WorkoutEngine.toggleExerciseChecked) + side effects */ },
///     onSetLogged: { exercise, set, completed, total in /* start rest timer */ },
///     restSecondsLeft: rest?.secondsLeft, onCancelRest: { ... },
///     onEditNote: { overlay = .note(...) }, onShowDescription: { ... }, onShowChart: { ... })
/// ```
/// Going to checked (not unchecking) first confirms every typed-but-unconfirmed set and collapses the
/// drawer, then calls `onToggleChecked`. The card's spring is `stiffness 380 / damping 32`
/// (SwiftUI `response 0.322, dampingFraction 0.821`) — hosts animating list reorders should use `ExerciseCardView.layoutSpring`.
struct ExerciseCardView: View {
    let exercise: Exercise
    let checked: Bool
    let workoutId: String
    let variantId: String
    @Binding var expanded: Bool
    var nestedInSuperset: Bool
    var supersetNextName: String?
    var onToggleChecked: () -> Void
    var onSetLogged: (Exercise, SetEntry, Int, Int) -> Void
    var restSecondsLeft: Int?
    var onCancelRest: () -> Void
    var onEditNote: (Exercise) -> Void
    var onShowDescription: (Exercise) -> Void
    var onShowChart: (Exercise) -> Void

    @Environment(GampetooStore.self) private var store
    @State private var mounted: Bool

    /// framer-motion `{type:"spring", stiffness:380, damping:32}`.
    static let layoutSpring = Animation.spring(response: 0.322, dampingFraction: 0.821)
    /// framer-motion `{type:"spring", stiffness:320, damping:32}` (drawer height).
    static let drawerSpring = Animation.spring(response: 0.351, dampingFraction: 0.894)

    init(
        exercise: Exercise,
        checked: Bool,
        workoutId: String,
        variantId: String,
        expanded: Binding<Bool>,
        nestedInSuperset: Bool = false,
        supersetNextName: String? = nil,
        onToggleChecked: @escaping () -> Void,
        onSetLogged: @escaping (Exercise, SetEntry, Int, Int) -> Void = { _, _, _, _ in },
        restSecondsLeft: Int? = nil,
        onCancelRest: @escaping () -> Void = {},
        onEditNote: @escaping (Exercise) -> Void = { _ in },
        onShowDescription: @escaping (Exercise) -> Void = { _ in },
        onShowChart: @escaping (Exercise) -> Void = { _ in }
    ) {
        self.exercise = exercise
        self.checked = checked
        self.workoutId = workoutId
        self.variantId = variantId
        self._expanded = expanded
        self.nestedInSuperset = nestedInSuperset
        self.supersetNextName = supersetNextName
        self.onToggleChecked = onToggleChecked
        self.onSetLogged = onSetLogged
        self.restSecondsLeft = restSecondsLeft
        self.onCancelRest = onCancelRest
        self.onEditNote = onEditNote
        self.onShowDescription = onShowDescription
        self.onShowChart = onShowChart
        self._mounted = State(initialValue: expanded.wrappedValue)
    }

    private var username: String { store.currentUsername ?? "" }

    private var planNote: String {
        ExerciseNoteStore(store: store.kvStore)
            .getExerciseNote(workoutId: workoutId, variantId: variantId, exerciseId: exercise.id, username: username)
    }

    var body: some View {
        let note = planNote
        VStack(alignment: .leading, spacing: 0) {
            // Collapsed row: name + note button + toggle (gap-3).
            HStack(spacing: 12) {
                Button {
                    withAnimation(Self.drawerSpring) { expanded.toggle() }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        title
                        if !note.isEmpty {
                            Text(note)
                                .font(GampetooFont.font(size: 11, weight: .medium))
                                .foregroundStyle(GampetooColors.avocadoYellow.opacity(0.85))
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(expanded ? [.isButton, .isSelected] : .isButton)

                noteButton(hasNote: !note.isEmpty)

                ExerciseToggle(checked: checked, onChange: handleToggleChecked)
            }

            ExerciseDrawer(expanded: expanded) {
                VStack(alignment: .leading, spacing: 0) {
                    if let next = supersetNextName {
                        Text("⚡ سوپرست — بلافاصله بعدش: \(next)")
                            .font(GampetooFont.font(size: 11, weight: .medium))
                            .foregroundStyle(GampetooColors.avocadoYellow)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(GampetooColors.avocadoYellow.opacity(0.10)))
                            .padding(.top, 10)
                    }
                    if mounted {
                        ExerciseSetLoggerView(
                            exercise: exercise,
                            restSecondsLeft: restSecondsLeft,
                            onCancelRest: onCancelRest,
                            onSetLogged: onSetLogged,
                            onShowDescription: onShowDescription,
                            onShowChart: onShowChart)
                    }
                }
            }
        }
        .padding(10)
        .modifier(CardSurface(nested: nestedInSuperset))
        .opacity(checked ? 0.5 : 1)
        .animation(.easeInOut(duration: 0.15), value: checked)
        .onChange(of: expanded) { _, isOpen in
            if isOpen {
                mounted = true
            } else {
                // Unmount after the collapse spring so the drawer stops being live (web: AnimatePresence exit).
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    if !expanded { mounted = false }
                }
            }
        }
    }

    /// `<h2 text-sm font-bold>` name + inline `text-[10px] text-white/40 ms-1.5` English name.
    private var title: some View {
        var t = Text(exercise.name)
            .font(GampetooFont.font(size: 14, weight: .bold))
            .foregroundColor(.white)
        if let en = exercise.nameEn, !en.isEmpty {
            t = t + Text("\u{2002}").font(GampetooFont.font(size: 12))
                + Text(en).font(GampetooFont.font(size: 10)).foregroundColor(.white.opacity(0.4))
        }
        return t.multilineTextAlignment(.leading)
    }

    private func noteButton(hasNote: Bool) -> some View {
        Button {
            GampetooHaptics.light()
            onEditNote(exercise)
        } label: {
            Image(systemName: "note.text")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(hasNote ? GampetooColors.avocadoYellow : .white)
                .frame(width: 32, height: 32)
                .background {
                    if hasNote {
                        Circle().fill(GampetooColors.avocadoYellow.opacity(0.20))
                    } else {
                        Color.clear.gampetooGlassChip(cornerRadius: 16)
                    }
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(hasNote ? "ویرایش یادداشت این حرکت در این پلن" : "افزودن یادداشت برای این حرکت در این پلن")
    }

    private func handleToggleChecked() {
        if !checked {
            // Confirm typed-but-unconfirmed sets so they count toward PR / strength charts, then close the drawer.
            ExerciseSetLogEngine(store: store.kvStore).confirmAllSets(exercise.id, username: username)
            store.notifyMutation(baseKey: SyncKeys.exerciseSetLog)
            withAnimation(Self.drawerSpring) { expanded = false }
        }
        onToggleChecked()
    }
}

private struct CardSurface: ViewModifier {
    let nested: Bool
    func body(content: Content) -> some View {
        if nested {
            content.gampetooGlassChip(cornerRadius: 16)       // glass-chip rounded-2xl
        } else {
            content.gampetooGlassPanel(cornerRadius: 16)      // glass-panel rounded-2xl
        }
    }
}

/// Height-animating drawer (`initial {height:0} → auto`, `-mx-1 px-1 overflow-hidden`).
private struct ExerciseDrawer<Content: View>: View {
    let expanded: Bool
    @ViewBuilder var content: () -> Content
    @State private var measured: CGFloat = 0

    var body: some View {
        content()
            .padding(.horizontal, 4)
            .fixedSize(horizontal: false, vertical: true)
            .background(GeometryReader { geo in
                Color.clear.preference(key: DrawerHeightKey.self, value: geo.size.height)
            })
            .onPreferenceChange(DrawerHeightKey.self) { measured = $0 }
            .frame(height: expanded ? measured : 0, alignment: .top)
            .clipped()
            .padding(.horizontal, -4)
            .animation(ExerciseCardView.drawerSpring, value: measured)
            .allowsHitTesting(expanded)
            .accessibilityHidden(!expanded)
    }
}

private struct DrawerHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// `Toggle.tsx`: 44x24 track (lime / white 20%), 20pt white thumb inset 2pt, slides left 20pt when on, 200ms.
struct ExerciseToggle: View {
    let checked: Bool
    let onChange: () -> Void

    var body: some View {
        Button {
            GampetooHaptics.light()
            onChange()
        } label: {
            ZStack(alignment: .trailing) {
                Capsule().fill(checked ? GampetooColors.avocadoLime : Color.white.opacity(0.20))
                Circle().fill(Color.white)
                    .frame(width: 20, height: 20)
                    .shadow(color: .black.opacity(0.10), radius: 3, x: 0, y: 2)
                    .padding(2)
                    .offset(x: checked ? -20 : 0)
            }
            .frame(width: 44, height: 24)
            // Thumb anchored at the physical right edge, exactly like the web.
            .environment(\.layoutDirection, .leftToRight)
            .animation(.easeInOut(duration: 0.2), value: checked)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(checked ? "روشن" : "خاموش")
    }
}
