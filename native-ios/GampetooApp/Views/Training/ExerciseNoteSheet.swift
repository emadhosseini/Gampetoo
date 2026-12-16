import SwiftUI
import GampetooCore

/// Port of the modal in `src/components/ExerciseNoteButton.tsx` ("note for this exercise in this plan").
/// Place it in a full-screen overlay at the screen root (like `WaterLogSheet`); the note is read on
/// present and written through `ExerciseNoteStore` + `store.notifyMutation(baseKey: SyncKeys.exerciseNotes)`.
///
/// `ExerciseNoteSheet(isPresented:, workoutId:, variantId:, exerciseId:, exerciseName:, onSaved:)`
struct ExerciseNoteSheet: View {
    @Binding var isPresented: Bool
    let workoutId: String
    let variantId: String
    let exerciseId: String
    let exerciseName: String
    var onSaved: (String) -> Void = { _ in }

    init(
        isPresented: Binding<Bool>, workoutId: String, variantId: String, exerciseId: String,
        exerciseName: String, onSaved: @escaping (String) -> Void = { _ in }
    ) {
        self._isPresented = isPresented
        self.workoutId = workoutId
        self.variantId = variantId
        self.exerciseId = exerciseId
        self.exerciseName = exerciseName
        self.onSaved = onSaved
    }

    var body: some View {
        Color.clear
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .gampetooModal(isPresented: $isPresented) {
                ExerciseNoteCard(
                    isPresented: $isPresented, workoutId: workoutId, variantId: variantId,
                    exerciseId: exerciseId, exerciseName: exerciseName, onSaved: onSaved)
            }
    }
}

private struct ExerciseNoteCard: View {
    @Binding var isPresented: Bool
    let workoutId: String
    let variantId: String
    let exerciseId: String
    let exerciseName: String
    let onSaved: (String) -> Void

    @Environment(GampetooStore.self) private var store
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 16) {
            VStack(spacing: 4) {
                Text(exerciseName)
                    .font(GampetooFont.font(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                Text("این یادداشت فقط توی همین پلن نشون داده می‌شه")
                    .font(GampetooFont.font(size: 12))
                    .foregroundStyle(.white.opacity(0.5))
            }

            ZStack(alignment: .topLeading) {
                if draft.isEmpty {
                    Text("مثلاً: این حرکت رو با دست بسته انجام بده")
                        .font(GampetooFont.font(size: 14))
                        .foregroundStyle(.white.opacity(0.4))
                        .padding(.horizontal, 16).padding(.vertical, 16)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $draft)
                    .font(GampetooFont.font(size: 14))
                    .foregroundStyle(.white)
                    .tint(.white)
                    .scrollContentBackground(.hidden)
                    .focused($focused)
                    .padding(.horizontal, 11).padding(.vertical, 8)
            }
            .frame(height: 112) // rows=4
            .gampetooGlassChip(cornerRadius: 16)

            Button(action: save) {
                Text("ذخیره")
                    .font(GampetooFont.font(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .gampetooGlassAction(cornerRadius: 16)
            }
            .buttonStyle(GampetooPressScaleStyle())

            DashedCloseButton { isPresented = false }
        }
        .onAppear {
            draft = ExerciseNoteStore(store: store.kvStore).getExerciseNote(
                workoutId: workoutId, variantId: variantId, exerciseId: exerciseId,
                username: store.currentUsername ?? "")
            focused = true
        }
    }

    private func save() {
        GampetooHaptics.light()
        ExerciseNoteStore(store: store.kvStore).setExerciseNote(
            workoutId: workoutId, variantId: variantId, exerciseId: exerciseId, note: draft,
            username: store.currentUsername ?? "")
        store.notifyMutation(baseKey: SyncKeys.exerciseNotes)
        isPresented = false
        onSaved(draft.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

/// "توضیح حرکت" modal from `ExerciseSetLogger.tsx`: exercise name, description (`text-sm leading-7 text-white/80`), بستن.
/// `ExerciseDescriptionSheet(isPresented:, exerciseName:, description:)`
struct ExerciseDescriptionSheet: View {
    @Binding var isPresented: Bool
    let exerciseName: String
    let description: String

    init(isPresented: Binding<Bool>, exerciseName: String, description: String) {
        self._isPresented = isPresented
        self.exerciseName = exerciseName
        self.description = description
    }

    var body: some View {
        Color.clear
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .gampetooModal(isPresented: $isPresented) {
                VStack(spacing: 16) {
                    Text(exerciseName)
                        .font(GampetooFont.font(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                    Text(description)
                        .font(GampetooFont.font(size: 14))
                        .foregroundStyle(.white.opacity(0.8))
                        .lineSpacing(8)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    DashedCloseButton { isPresented = false }
                }
            }
    }
}

struct DashedCloseButton: View {
    let action: () -> Void
    var body: some View {
        Button {
            GampetooHaptics.light()
            action()
        } label: {
            Text("بستن")
                .font(GampetooFont.font(size: 16, weight: .medium))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(.white.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                .contentShape(Rectangle())
        }
        .buttonStyle(GampetooPressScaleStyle())
    }
}

/// Which exercise overlay is up. Hold as `@State var overlay: ExerciseOverlay?` in the host screen,
/// set it from the card closures, and put `ExerciseOverlayHost(overlay: $overlay)` in a root overlay.
enum ExerciseOverlay: Equatable {
    case note(workoutId: String, variantId: String, exercise: Exercise)
    case description(Exercise)
}

/// Renders the note / description modal for `overlay`. `ExerciseOverlayHost(overlay:onNoteSaved:)`.
struct ExerciseOverlayHost: View {
    @Binding var overlay: ExerciseOverlay?
    var onNoteSaved: (String) -> Void = { _ in }

    @State private var lastNote: (workoutId: String, variantId: String, exercise: Exercise)?
    @State private var lastDescription: Exercise?

    init(overlay: Binding<ExerciseOverlay?>, onNoteSaved: @escaping (String) -> Void = { _ in }) {
        self._overlay = overlay
        self.onNoteSaved = onNoteSaved
    }

    var body: some View {
        ZStack {
            ExerciseNoteSheet(
                isPresented: Binding(
                    get: { if case .note = overlay { return true } else { return false } },
                    set: { if !$0 { overlay = nil } }),
                workoutId: lastNote?.workoutId ?? "", variantId: lastNote?.variantId ?? WorkoutVariant.defaultId,
                exerciseId: lastNote?.exercise.id ?? "", exerciseName: lastNote?.exercise.name ?? "",
                onSaved: onNoteSaved)
            ExerciseDescriptionSheet(
                isPresented: Binding(
                    get: { if case .description = overlay { return true } else { return false } },
                    set: { if !$0 { overlay = nil } }),
                exerciseName: lastDescription?.name ?? "", description: lastDescription?.description ?? "")
        }
        .onChange(of: overlay, initial: true) { _, new in
            switch new {
            case .note(let w, let v, let e): lastNote = (w, v, e)
            case .description(let e): lastDescription = e
            case nil: break
            }
        }
    }
}
