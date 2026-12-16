import SwiftUI
import GampetooCore

private let red400 = Color(red: 248 / 255, green: 113 / 255, blue: 113 / 255)

private func fa(_ n: Int) -> String { DateUtility.toPersianDigits(String(n)) }

/// Collects the synced keys an engine wrote so the view can `notifyMutation` them on the main actor.
private final class MutatedKeys: @unchecked Sendable {
    var keys = Set<String>()
}

private struct SearchListHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// Port of `WorkoutDetailPage.tsx` (`/settings/workouts/:id`): plans (variants) row with rename/delete, search,
/// specialized warmup, per-group exercise editing (toggle, sets, reps, pyramid, notes, supersets, duplicates),
/// catalogue pickers and Save.
///
/// Full-screen content view; draws its own header with the back chevron. Needs `GampetooStore` in the environment.
/// Edits stay in local drafts until "ذخیره"; calling `onBack` without saving discards them (as on the web).
/// Plan rename of an existing plan / the default plan, and plan deletion, persist immediately (as on the web).
public struct WorkoutDetailPageView: View {
    let workoutId: String
    let onBack: () -> Void

    @Environment(GampetooStore.self) private var store

    private static let defaultKey = WorkoutVariant.defaultId

    private enum NameModal: Equatable { case create, rename }

    private struct PickerRequest: Equatable {
        var label: String
        var groupId: String?
        var allowDuplicates: Bool
    }

    @State private var loaded = false
    @State private var workout: WorkoutDefinition?
    @State private var catalogue: [Exercise] = []
    @State private var warmup: SpecializedWarmup?
    @State private var warmupGroups: [WarmupGroup] = []
    @State private var variants: [WorkoutVariant] = []
    @State private var defaultPlanName = WorkoutPlanNames.fallbackName

    @State private var openGroupId: String?
    @State private var otherGroupsOpen = false
    @State private var openOtherGroupId: String?
    @State private var warmupSectionOpen = false
    @State private var saved = false
    @State private var query = ""
    @State private var searchListHeight: CGFloat = 0

    @State private var editingVariantId: String?
    @State private var renameDrawerOpen = false
    @State private var pendingVariants: [WorkoutLibraryEditor.PendingPlan] = []
    @State private var drafts: [String: [ExerciseGroup]] = [:]
    @State private var warmupDirty = false

    @State private var nameModal: NameModal?
    @State private var nameDraft = ""
    @State private var confirmDelete = false
    @State private var supersetSourceId: String?
    @State private var lastSupersetSource: Exercise?
    @State private var picker: PickerRequest?
    @State private var overlay: ExerciseOverlay?
    @State private var noteRevision = 0

    public init(workoutId: String, onBack: @escaping () -> Void) {
        self.workoutId = workoutId
        self.onBack = onBack
    }

    // MARK: Derived

    private var username: String { store.currentUsername ?? "" }
    private var currentKey: String { editingVariantId ?? Self.defaultKey }
    private var isWarmupWorkout: Bool { workout?.id == "warmup" }
    private var supportsVariants: Bool { !isWarmupWorkout && !(workout?.groups ?? []).isEmpty }
    private var dirty: Bool { warmupDirty || !drafts.isEmpty }

    private func sourceGroups(for key: String) -> [ExerciseGroup] {
        if key == Self.defaultKey { return workout?.groups ?? [] }
        if let v = variants.first(where: { $0.id == key }) { return v.groups }
        if pendingVariants.contains(where: { $0.id == key }) {
            return WorkoutDraftEditing.blankGroups(from: workout?.groups ?? [])
        }
        return []
    }

    private var groups: [ExerciseGroup] { drafts[currentKey] ?? sourceGroups(for: currentKey) }

    private func edit(_ transform: ([ExerciseGroup]) -> [ExerciseGroup]) {
        saved = false
        drafts[currentKey] = transform(groups)
    }

    private func note(_ exerciseId: String) -> String {
        _ = noteRevision
        return ExerciseNoteStore(store: store.kvStore)
            .getExerciseNote(workoutId: workoutId, variantId: currentKey, exerciseId: exerciseId, username: username)
    }

    // MARK: Body

    public var body: some View {
        ZStack(alignment: .top) {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 24) {
                    if let workout {
                        if supportsVariants { plansSection }
                        content(workout)
                        if !groups.isEmpty || warmup != nil {
                            TrainingPrimaryButton(title: saved ? "ذخیره شد ✅" : "ذخیره", fontSize: 18, verticalPadding: 16) {
                                save()
                            }
                        }
                    } else if loaded {
                        Text("تمرین پیدا نشد.")
                            .font(GampetooFont.font(size: 16))
                            .foregroundStyle(.white)
                            .padding(.vertical, 40)
                    }
                }
                .padding(.horizontal, 20)
                // pt-2 + the sticky header row (36) + space-y-6
                .padding(.top, 8 + 36 + 24)
                .padding(.bottom, 20)
            }
            .scrollDismissesKeyboard(.interactively)

            header
        }
        .environment(\.layoutDirection, .rightToLeft)
        .gampetooModal(isPresented: modalBinding($nameModal)) { nameModalContent }
        .gampetooModal(isPresented: modalBinding($supersetSourceId)) { supersetModalContent }
        .gampetooModal(isPresented: modalBinding($picker)) { pickerModalContent }
        .overlay {
            ExerciseOverlayHost(overlay: $overlay, onNoteSaved: { _ in noteRevision += 1 })
        }
        .alert("این پلن حذف بشه؟ این کار قابل بازگشت نیست.", isPresented: $confirmDelete) {
            Button("لغو", role: .cancel) {}
            Button("حذف", role: .destructive) { deleteCurrentVariant() }
        }
        .onAppear {
            guard !loaded else { return }
            reload()
            warmupGroups = warmup?.groups ?? []
            catalogue = SupersetEngine.flattenCatalogue(store.workoutEngine.getLibrary(username: username))
            loaded = true
        }
    }

    private func modalBinding<T>(_ value: Binding<T?>) -> Binding<Bool> {
        Binding(get: { value.wrappedValue != nil }, set: { if !$0 { value.wrappedValue = nil } })
    }

    private var header: some View {
        ZStack {
            if let workout {
                Text("تمرین \(workout.title)")
                    .font(GampetooFont.font(size: 24, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 64)
            }
            HStack {
                LibraryBackButton(action: onBack)
                Spacer()
                if dirty && (!groups.isEmpty || warmup != nil) {
                    Button(action: save) {
                        Text("ذخیره")
                            .font(GampetooFont.font(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16).padding(.vertical, 8)
                            .gampetooGlassAction(cornerRadius: 999)
                            .contentShape(Capsule())
                    }
                    .buttonStyle(GampetooPressScaleStyle())
                }
            }
            .padding(.horizontal, 20)
        }
        .frame(height: 36)
        .padding(.top, 8)
    }

    // MARK: Plans

    private var plansSection: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                planPill(id: nil, name: defaultPlanName)
                ForEach(variants) { v in planPill(id: v.id, name: v.name) }
                ForEach(pendingVariants, id: \.id) { p in planPill(id: p.id, name: p.name) }
                Button {
                    GampetooHaptics.light()
                    nameDraft = ""
                    nameModal = .create
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .gampetooGlassAction(cornerRadius: 18)
                        .contentShape(Circle())
                }
                .buttonStyle(GampetooPressScaleStyle())
                .accessibilityLabel("ذخیره به عنوان پلن جدید")
            }

            if renameDrawerOpen {
                HStack(spacing: 6) {
                    drawerChip("pencil", "تغییر نام", color: .white) {
                        nameDraft = editingVariantName ?? defaultPlanName
                        nameModal = .rename
                    }
                    if editingVariantId != nil {
                        drawerChip("trash", "حذف این پلن", color: red400) {
                            if pendingVariants.contains(where: { $0.id == editingVariantId }) {
                                deleteCurrentVariant()
                            } else {
                                confirmDelete = true
                            }
                        }
                    }
                }
                .padding(.top, 6)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private func planPill(id: String?, name: String) -> some View {
        let selected = editingVariantId == id
        return HStack(spacing: 6) {
            Button {
                GampetooHaptics.selection()
                switchTo(id)
            } label: {
                Text(name)
                    .font(GampetooFont.font(size: 14, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button {
                GampetooHaptics.light()
                togglePencil(id)
            } label: {
                Image(systemName: "pencil")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.5))
                    .frame(width: 12)
                    .padding(.vertical, 12)
                    .padding(.horizontal, 6)
                    .contentShape(Rectangle())
                    .padding(.horizontal, -6)
                    .padding(.vertical, -4)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("ویرایش \(name)")
        }
        .padding(.horizontal, 12)
        .frame(minWidth: 0, maxWidth: .infinity)
        .background(Capsule().fill(GampetooColors.avocadoYellow.opacity(selected ? 0.12 : 0)))
        .gampetooGlassChip(cornerRadius: 999)
        .overlay(
            Capsule()
                .strokeBorder(GampetooColors.avocadoYellow.opacity(selected ? 0.9 : 0), lineWidth: 1.5)
                .allowsHitTesting(false))
    }

    private func drawerChip(_ icon: String, _ title: String, color: Color, action: @escaping () -> Void) -> some View {
        Button {
            GampetooHaptics.light()
            action()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 11, weight: .semibold))
                Text(title).font(GampetooFont.font(size: 12, weight: .medium))
            }
            .foregroundStyle(color)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .gampetooGlassChip(cornerRadius: 999)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var editingVariantName: String? {
        guard let id = editingVariantId else { return nil }
        return variants.first { $0.id == id }?.name ?? pendingVariants.first { $0.id == id }?.name
    }

    // MARK: Main content

    @ViewBuilder private func content(_ workout: WorkoutDefinition) -> some View {
        let groups = self.groups
        let presentIds = Set(groups.flatMap(\.exercises).map(\.id))

        VStack(spacing: 12) {
            if !groups.isEmpty {
                searchSection(groups)
            }

            if warmup != nil {
                warmupSection
            }

            if groups.isEmpty {
                Text("حرکتی برای این تمرین هنوز اضافه نشده — به‌زودی اضافه می‌شه.")
                    .font(GampetooFont.font(size: 16))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(24)
                    .gampetooGlassPanel(cornerRadius: 16)
            }

            ForEach(groups) { group in
                groupCard(group, all: groups)
            }

            if !isWarmupWorkout && !groups.isEmpty {
                let others = WorkoutDraftEditing.otherMuscleGroups(catalogue: catalogue, presentIds: presentIds)
                if !others.isEmpty {
                    otherGroupsCard(others)
                }
                ExerciseSearchPickerButton(label: "افزودن سریع از همه دسته‌های عضلانی") {
                    picker = PickerRequest(label: "افزودن سریع از همه دسته‌های عضلانی", groupId: nil, allowDuplicates: true)
                }
            }
        }
    }

    private func row(_ exercise: Exercise, groupId: String, all: [ExerciseGroup]) -> some View {
        let editable = !isWarmupWorkout
        return LibraryExerciseEditRow(
            exercise: exercise,
            isWarmupWorkout: isWarmupWorkout,
            note: isWarmupWorkout ? "" : note(exercise.id),
            partnerNames: SupersetEngine.partnerNames(of: exercise, in: all),
            onUpdate: { patch in
                edit { WorkoutDraftEditing.update($0, groupId: groupId, exerciseId: exercise.id, patch) }
            },
            onOpenNote: { overlay = .note(workoutId: workoutId, variantId: currentKey, exercise: exercise) },
            onOpenSuperset: editable ? { supersetSourceId = exercise.id } : nil,
            onUnlinkSuperset: editable ? { edit { SupersetEngine.unlink(exerciseId: exercise.id, in: $0) } } : nil,
            onDuplicate: editable ? { edit { WorkoutDraftEditing.duplicate($0, groupId: groupId, exercise: exercise) } } : nil,
            onDeleteDuplicate: editable
                ? { edit { WorkoutDraftEditing.deleteDuplicate($0, groupId: groupId, exerciseId: exercise.id) } } : nil)
    }

    private func catalogueRow(_ exercise: Exercise) -> some View {
        var shown = exercise
        shown.enabled = false
        return LibraryExerciseEditRow(
            exercise: shown,
            isWarmupWorkout: false,
            note: note(exercise.id),
            onUpdate: { patch in
                // The row edits its disabled display copy; adding always lands enabled, like the web.
                var probe = shown
                patch(&probe)
                edit {
                    WorkoutDraftEditing.add($0, targetGroupId: nil, exercise: exercise, patch: { e in
                        let id = e.id
                        patch(&e)
                        e.id = id
                        if probe.enabled { e.enabled = true }
                    })
                }
            },
            onOpenNote: { overlay = .note(workoutId: workoutId, variantId: currentKey, exercise: exercise) })
    }

    private func searchSection(_ groups: [ExerciseGroup]) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15))
                    .foregroundStyle(Color.white.opacity(0.6))
                TextField("", text: $query, prompt: Text("جستجوی حرکت...").foregroundColor(Color.white.opacity(0.5)))
                    .font(GampetooFont.font(size: 14))
                    .foregroundStyle(.white)
                    .tint(GampetooColors.avocadoYellow)
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.6))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("پاک کردن")
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .gampetooGlassChip(cornerRadius: 999)

            if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let hits = WorkoutDraftEditing.searchResults(
                    groups: groups, catalogue: catalogue, query: query, isWarmupWorkout: isWarmupWorkout)
                if hits.isEmpty {
                    Text("حرکتی پیدا نشد.")
                        .font(GampetooFont.font(size: 14))
                        .foregroundStyle(Color.white.opacity(0.6))
                        .padding(.vertical, 8)
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 12) {
                            ForEach(hits) { hit in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(hit.fromCatalogue ? "\(hit.group.title) · از کل کتابخانه" : hit.group.title)
                                        .font(GampetooFont.font(size: 12))
                                        .foregroundStyle(Color.white.opacity(0.5))
                                        .padding(.horizontal, 4)
                                    if hit.fromCatalogue {
                                        catalogueRow(hit.exercise)
                                    } else {
                                        row(hit.exercise, groupId: hit.group.id, all: groups)
                                    }
                                }
                            }
                        }
                        .background(GeometryReader { Color.clear.preference(key: SearchListHeightKey.self, value: $0.size.height) })
                    }
                    .onPreferenceChange(SearchListHeightKey.self) { searchListHeight = $0 }
                    .frame(height: min(max(searchListHeight, 1), 320))
                }
            }
        }
    }

    private func sectionHeader<L: View>(open: Bool, iconSize: CGFloat = 16, @ViewBuilder label: () -> L, toggle: @escaping () -> Void) -> some View {
        Button {
            GampetooHaptics.light()
            toggle()
        } label: {
            HStack(spacing: 8) {
                label()
                Spacer(minLength: 0)
                Image(systemName: "chevron.down")
                    .font(.system(size: iconSize, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.9))
                    .rotationEffect(.degrees(open ? 180 : 0))
                    .animation(.easeInOut(duration: 0.15), value: open)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var warmupSection: some View {
        VStack(spacing: 16) {
            sectionHeader(open: warmupSectionOpen) {
                Text("گرم کردن تخصصی")
                    .font(GampetooFont.font(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
            } toggle: {
                warmupSectionOpen.toggle()
            }
            if warmupSectionOpen {
                VStack(spacing: 12) {
                    ForEach(warmupGroups) { group in
                        LibraryWarmupGroupRow(group: group) {
                            saved = false
                            warmupDirty = true
                            warmupGroups = WarmupDraftEditing.toggled(warmupGroups, id: group.id)
                        }
                    }
                }
            }
        }
        .padding(16)
        .gampetooGlassPanel(cornerRadius: 16)
    }

    private func groupCard(_ group: ExerciseGroup, all: [ExerciseGroup]) -> some View {
        let isOpen = openGroupId == group.id
        let enabledCount = group.exercises.filter(\.enabled).count
        return VStack(spacing: 16) {
            sectionHeader(open: isOpen) {
                Text(group.title)
                    .font(GampetooFont.font(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.leading)
                if enabledCount > 0 {
                    Text("\(fa(enabledCount)) فعال")
                        .font(GampetooFont.font(size: 11, weight: .semibold))
                        .foregroundStyle(GampetooColors.avocadoLime)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(Capsule().fill(GampetooColors.avocadoLime.opacity(0.2)))
                }
            } toggle: {
                openGroupId = isOpen ? nil : group.id
            }
            if isOpen {
                VStack(spacing: 16) {
                    ForEach(WorkoutDraftEditing.enabledFirst(group.exercises)) { exercise in
                        row(exercise, groupId: group.id, all: all)
                    }
                    ExerciseSearchPickerButton {
                        picker = PickerRequest(label: "جست‌وجو از تمرین‌های دیگه", groupId: group.id, allowDuplicates: !isWarmupWorkout)
                    }
                }
            }
        }
        .padding(16)
        .gampetooGlassPanel(cornerRadius: 16)
    }

    private func otherGroupsCard(_ others: [ExerciseGroup]) -> some View {
        VStack(spacing: 16) {
            sectionHeader(open: otherGroupsOpen) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("سایر دسته‌های عضلانی")
                        .font(GampetooFont.font(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                    Text("انتخاب آزاد از تمام حرکات (جلو بازو، پشت، پا، شکم و...)")
                        .font(GampetooFont.font(size: 12))
                        .foregroundStyle(Color.white.opacity(0.5))
                        .multilineTextAlignment(.leading)
                }
            } toggle: {
                otherGroupsOpen.toggle()
            }
            if otherGroupsOpen {
                VStack(spacing: 12) {
                    ForEach(others) { other in
                        let isSubOpen = openOtherGroupId == other.id
                        VStack(spacing: 12) {
                            sectionHeader(open: isSubOpen, iconSize: 13) {
                                (Text(other.title).font(GampetooFont.font(size: 14, weight: .semibold)).foregroundColor(.white)
                                    + Text("  (\(fa(other.exercises.count)))")
                                        .font(GampetooFont.font(size: 12)).foregroundColor(Color.white.opacity(0.45)))
                            } toggle: {
                                openOtherGroupId = isSubOpen ? nil : other.id
                            }
                            if isSubOpen {
                                LazyVStack(spacing: 12) {
                                    ForEach(other.exercises) { exercise in
                                        catalogueRow(exercise)
                                    }
                                }
                            }
                        }
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(Color.white.opacity(0.05))
                                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)))
                    }
                }
            }
        }
        .padding(16)
        .gampetooGlassPanel(cornerRadius: 16)
    }

    // MARK: Modals

    private var nameModalContent: some View {
        let trimmed = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        return VStack(spacing: 16) {
            Text(nameModal == .rename ? "تغییر نام پلن" : "نام پلن جدید")
                .font(GampetooFont.font(size: 18, weight: .bold))
                .foregroundStyle(.white)
            LibraryNameField(text: $nameDraft)
            TrainingPrimaryButton(title: "ذخیره") {
                guard !trimmed.isEmpty else { return }
                if nameModal == .rename { rename(to: trimmed) } else { createPlan(named: trimmed) }
            }
            .opacity(trimmed.isEmpty ? 0.4 : 1)
            .disabled(trimmed.isEmpty)
            DashedCloseButton { nameModal = nil }
        }
    }

    @ViewBuilder private var supersetModalContent: some View {
        let all = groups.flatMap(\.exercises)
        if let source = all.first(where: { $0.id == supersetSourceId }) ?? lastSupersetSource {
            SupersetPickerSheet(
                source: source,
                planExercises: all.filter(\.enabled),
                catalogue: catalogue,
                note: { note($0) },
                onClose: { supersetSourceId = nil },
                onPairExisting: { target in
                    edit { SupersetEngine.pairExisting(sourceId: source.id, targetId: target, in: $0) }
                },
                onPairFromCatalogue: { exercise in
                    edit { SupersetEngine.pairFromCatalogue(sourceId: source.id, catalogueExercise: exercise, in: $0) }
                },
                onUnlink: { id in edit { SupersetEngine.unlink(exerciseId: id, in: $0) } })
            .onAppear { lastSupersetSource = source }
        }
    }

    @ViewBuilder private var pickerModalContent: some View {
        if let request = picker {
            ExerciseSearchPickerSheet(
                label: request.label,
                catalogue: catalogue,
                existingIds: groups.flatMap(\.exercises).map(\.id),
                allowDuplicates: request.allowDuplicates,
                onPick: { exercise in
                    edit {
                        WorkoutDraftEditing.add($0, targetGroupId: request.groupId, exercise: exercise, allowDuplicateIfEnabled: true)
                    }
                },
                onClose: { picker = nil })
        }
    }

    // MARK: Actions

    private func reload() {
        workout = store.workoutEngine.getWorkout(id: workoutId, username: username)
        warmup = WarmupEngine(store: store.kvStore).getSpecializedWarmup(workoutType: workoutId, username: username)
        variants = store.workoutEngine.getVariants(for: workoutId, username: username)
        defaultPlanName = WorkoutPlanNames(store: store.kvStore).defaultPlanName(workoutId: workoutId, username: username)
    }

    /// Runs engine writes and marks every touched synced key as locally changed.
    private func write<T>(_ body: (WorkoutLibraryEditor, @escaping (String, String) -> Void) -> T) -> T {
        let box = MutatedKeys()
        let onMutation: (String, String) -> Void = { _, key in box.keys.insert(key) }
        // No callback on this ProgramEngine would leave unassigned variants unsynced.
        let editor = WorkoutLibraryEditor(
            store: store.kvStore,
            programEngine: ProgramEngine(store: store.kvStore, onUserMutation: onMutation),
            onUserMutation: onMutation)
        let result = body(editor, onMutation)
        for key in box.keys { store.notifyMutation(baseKey: key) }
        return result
    }

    private func save() {
        guard let workout else { return }
        GampetooHaptics.success()
        let currentDrafts = drafts
        let pending = pendingVariants
        let ids = variants.map(\.id)
        let user = username
        let warmupType = warmup?.workoutType
        let warmupDraft = warmupGroups
        let idMap = write { editor, onMutation -> [String: String] in
            let map = editor.saveDrafts(
                workoutId: workout.id, drafts: currentDrafts, existingVariantIds: ids, pending: pending, username: user)
            if let warmupType {
                WarmupDraftEditing.save(
                    warmupDraft, workoutType: warmupType,
                    engine: WarmupEngine(store: store.kvStore, onUserMutation: onMutation), username: user)
            }
            return map
        }

        pendingVariants = []
        drafts = [:]
        warmupDirty = false
        reload()
        if let id = editingVariantId, let real = idMap[id] { editingVariantId = real }

        GampetooWidgetSnapshot.push(store: store)
        GampetooWatchContext.push(store: store)
        let s = store
        Task { await s.syncNow() }

        saved = true
    }

    private func switchTo(_ id: String?) {
        editingVariantId = id
        withAnimation(libraryDrawerSpring) { renameDrawerOpen = false }
        saved = false
    }

    private func togglePencil(_ id: String?) {
        withAnimation(libraryDrawerSpring) {
            if editingVariantId == id {
                renameDrawerOpen.toggle()
            } else {
                editingVariantId = id
                renameDrawerOpen = true
                saved = false
            }
        }
    }

    private func createPlan(named name: String) {
        let tempId = UUID().uuidString.lowercased()
        pendingVariants.append(.init(id: tempId, name: name))
        drafts[tempId] = WorkoutDraftEditing.blankGroups(from: workout?.groups ?? [])
        editingVariantId = tempId
        nameModal = nil
        saved = false
    }

    private func rename(to name: String) {
        let user = username
        if let id = editingVariantId {
            if let idx = pendingVariants.firstIndex(where: { $0.id == id }) {
                pendingVariants[idx].name = name
            } else {
                write { editor, _ in editor.renameVariant(variantId: id, name: name, username: user) }
            }
        } else {
            let wid = workoutId
            write { _, onMutation in
                WorkoutPlanNames(store: store.kvStore, onUserMutation: onMutation)
                    .setDefaultPlanName(workoutId: wid, name: name, username: user)
            }
        }
        reload()
        nameModal = nil
    }

    private func deleteCurrentVariant() {
        guard let id = editingVariantId else { return }
        if pendingVariants.contains(where: { $0.id == id }) {
            pendingVariants.removeAll { $0.id == id }
        } else {
            let user = username
            write { editor, _ in editor.deleteVariant(variantId: id, username: user) }
            reload()
        }
        drafts.removeValue(forKey: id)
        switchTo(nil)
    }
}

/// `glass-chip w-full rounded-xl p-4 text-center` text field with autofocus.
private struct LibraryNameField: View {
    @Binding var text: String
    @FocusState private var focused: Bool

    var body: some View {
        TextField("", text: $text, prompt: Text("مثلاً پوش B").foregroundColor(Color.white.opacity(0.4)))
            .font(GampetooFont.font(size: 16))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .tint(.white)
            .focused($focused)
            .padding(16)
            .gampetooGlassChip(cornerRadius: 12)
            .onAppear { focused = true }
    }
}
