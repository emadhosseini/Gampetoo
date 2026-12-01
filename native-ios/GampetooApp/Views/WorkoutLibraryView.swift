import SwiftUI
import GampetooCore

/// Browse all 22 workouts / 6 categories and toggle exercises or edit sets & reps.
public struct WorkoutLibraryView: View {
    @Environment(GampetooStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var searchText = ""

    private var username: String { store.currentUsername ?? "" }

    private var library: [WorkoutDefinition] {
        _ = store.revision
        return store.workoutEngine.getLibrary(username: username)
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    TextField("جستجوی حرکت (مثلاً پرس سینه، اسکوات...)", text: $searchText)
                        .font(GampetooFont.font(size: 14.5, weight: .medium))
                        .foregroundStyle(.white)
                        .padding(14)
                        .gampetooGlassChip(cornerRadius: 16)

                    if !searchText.trimmingCharacters(in: .whitespaces).isEmpty {
                        let hits = store.workoutEngine.searchExercises(query: searchText, username: username)
                        if hits.isEmpty {
                            Text("حرکتی پیدا نشد.")
                                .font(GampetooFont.font(size: 14, weight: .medium))
                                .foregroundStyle(Color.white.opacity(0.65))
                                .padding(.top, 24)
                        } else {
                            ForEach(hits) { ex in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(ex.name)
                                            .font(GampetooFont.font(size: 14.5, weight: .bold))
                                            .foregroundStyle(.white)
                                        if let en = ex.nameEn {
                                            Text(en)
                                                .font(.system(size: 11.5))
                                                .foregroundStyle(Color.white.opacity(0.55))
                                        }
                                    }
                                    Spacer()
                                    Text("\(DateUtility.toPersianDigits("\(ex.sets)"))×\(DateUtility.toPersianDigits("\(ex.reps)"))")
                                        .font(GampetooFont.font(size: 12.5, weight: .bold))
                                        .foregroundStyle(GampetooColors.avocadoYellow)
                                }
                                .padding(14)
                                .gampetooGlassPanel(cornerRadius: 18)
                            }
                        }
                    } else {
                        ForEach(library) { workout in
                            let enabledCount = workout.groups.flatMap(\.exercises).filter(\.enabled).count
                            let totalCount = workout.groups.flatMap(\.exercises).count
                            let variantsCount = store.workoutEngine.getVariants(for: workout.id, username: username).count

                            NavigationLink {
                                WorkoutDetailEditorView(workoutId: workout.id)
                                    .environment(store)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "dumbbell.fill")
                                        .font(.system(size: 18))
                                        .foregroundStyle(GampetooColors.avocadoYellow)
                                        .frame(width: 40, height: 40)
                                        .gampetooGlassChip(cornerRadius: 14)

                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(workout.title)
                                            .font(GampetooFont.font(size: 15.5, weight: .bold))
                                            .foregroundStyle(.white)
                                        Text("\(DateUtility.toPersianDigits("\(enabledCount)")) فعال از \(DateUtility.toPersianDigits("\(totalCount)")) حرکت" + (variantsCount > 0 ? " • \(DateUtility.toPersianDigits("\(variantsCount)")) واریانت" : ""))
                                            .font(GampetooFont.font(size: 12, weight: .regular))
                                            .foregroundStyle(Color.white.opacity(0.68))
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.left")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(Color.white.opacity(0.55))
                                }
                                .padding(14)
                                .gampetooGlassPanel(cornerRadius: 20)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
            }
            .background(GampetooMeshBackground())
            .navigationTitle("کتابخانه تمرین‌ها")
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
    }
}

public struct WorkoutDetailEditorView: View {
    @Environment(GampetooStore.self) private var store
    public let workoutId: String

    private var username: String { store.currentUsername ?? "" }

    private var workout: WorkoutDefinition? {
        _ = store.revision
        return store.workoutEngine.getWorkout(id: workoutId, username: username)
    }

    public var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let workout {
                    ForEach(workout.groups) { group in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(group.title)
                                .font(GampetooFont.font(size: 15, weight: .bold))
                                .foregroundStyle(GampetooColors.avocadoYellow)

                            ForEach(group.exercises) { ex in
                                VStack(spacing: 8) {
                                    HStack(spacing: 10) {
                                        Button {
                                            GampetooHaptics.selection()
                                            store.workoutEngine.updateExerciseOverride(
                                                workoutId: workout.id,
                                                groupId: group.id,
                                                exerciseId: ex.id,
                                                enabled: !ex.enabled,
                                                username: username
                                            )
                                        } label: {
                                            Image(systemName: ex.enabled ? "checkmark.circle.fill" : "circle")
                                                .font(.system(size: 22))
                                                .foregroundStyle(ex.enabled ? GampetooColors.avocadoLime : Color.white.opacity(0.4))
                                        }
                                        .buttonStyle(.plain)

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(ex.name)
                                                .font(GampetooFont.font(size: 14, weight: .semibold))
                                                .foregroundStyle(.white)
                                            if let en = ex.nameEn {
                                                Text(en)
                                                    .font(.system(size: 11))
                                                    .foregroundStyle(Color.white.opacity(0.55))
                                            }
                                        }
                                        Spacer()
                                    }

                                    if ex.enabled {
                                        HStack(spacing: 14) {
                                            stepperPill(label: "ست", value: ex.sets) { delta in
                                                store.workoutEngine.updateExerciseOverride(
                                                    workoutId: workout.id,
                                                    groupId: group.id,
                                                    exerciseId: ex.id,
                                                    sets: max(1, ex.sets + delta),
                                                    username: username
                                                )
                                            }
                                            stepperPill(label: "تکرار", value: ex.reps) { delta in
                                                store.workoutEngine.updateExerciseOverride(
                                                    workoutId: workout.id,
                                                    groupId: group.id,
                                                    exerciseId: ex.id,
                                                    reps: max(1, ex.reps + delta),
                                                    username: username
                                                )
                                            }
                                        }
                                    }
                                }
                                .padding(12)
                                .gampetooGlassChip(
                                    cornerRadius: 16,
                                    ringColor: ex.enabled ? GampetooColors.avocadoLime.opacity(0.7) : nil
                                )
                            }
                        }
                        .padding(16)
                        .gampetooGlassPanel(cornerRadius: 22)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        }
        .background(GampetooMeshBackground())
        .navigationTitle(workout?.title ?? "تمرین")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func stepperPill(label: String, value: Int, onDelta: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(GampetooFont.font(size: 12, weight: .regular))
                .foregroundStyle(Color.white.opacity(0.7))
            Button("−") {
                GampetooHaptics.selection()
                onDelta(-1)
            }
            .frame(width: 26, height: 26)
            .gampetooGlassChip(cornerRadius: 8)
            Text(DateUtility.toPersianDigits("\(value)"))
                .font(GampetooFont.font(size: 13.5, weight: .bold))
                .frame(minWidth: 22)
            Button("+") {
                GampetooHaptics.selection()
                onDelta(1)
            }
            .frame(width: 26, height: 26)
            .gampetooGlassChip(cornerRadius: 8)
        }
        .foregroundStyle(.white)
    }
}
