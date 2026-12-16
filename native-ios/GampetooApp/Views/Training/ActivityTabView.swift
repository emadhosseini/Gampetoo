import SwiftUI
import GampetooCore

/// Port of `src/components/progress/ActivityTabRoot.tsx` — the "فعالیت" sub-tab of the training screen.
/// Date picker + workout-calorie card + "سایر فعالیت‌ها" card (manual / Apple Health entries).
///
/// - `scrollable == true` (default): wraps its content in a ScrollView (bottom padding for the dock).
/// - `scrollable == false`: plain content for embedding in a parent ScrollView (the log modal is then
///   attached to this content's bounds).
struct ActivityTabView: View {
    var scrollable: Bool = true

    @Environment(GampetooStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase

    @State private var selectedDate = DateUtility.todayLocalISO()
    @State private var activityModalOpen = false

    private var username: String? { store.currentUsername }

    var body: some View {
        Group {
            if scrollable {
                ScrollView(.vertical, showsIndicators: false) {
                    content.padding(.bottom, 132)
                }
            } else {
                content
            }
        }
        .overlay {
            ActivityLogSheet(isPresented: $activityModalOpen, date: selectedDate, onLogged: {})
        }
        .task { await syncAppleHealth() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await syncAppleHealth() } }
        }
    }

    private var content: some View {
        _ = store.revision
        let isToday = selectedDate == DateUtility.todayLocalISO()
        let workoutCalories = username.map {
            WorkoutCalorieEngine(store: store.kvStore).getWorkoutCalories(username: $0, date: selectedDate)
        } ?? 0
        let activity = ActivityLogEngine(store: store.kvStore)
        let manualCalories = username.map { activity.getActivityCalories(username: $0, date: selectedDate) } ?? 0
        let entries = username.map { activity.getActivityEntries(username: $0, date: selectedDate) } ?? []

        return VStack(spacing: 0) {
            GampetooWeeklyDatePicker(selectedDate: $selectedDate)

            VStack(spacing: 16) {
                workoutCard(isToday: isToday, calories: workoutCalories)

                OtherActivitiesCard(
                    manualCalories: manualCalories,
                    entries: entries,
                    onAdd: { activityModalOpen = true },
                    onRemove: remove
                )
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 20)
        }
        .environment(\.layoutDirection, .rightToLeft)
    }

    private func workoutCard(isToday: Bool, calories: Double) -> some View {
        VStack(spacing: 0) {
            Image(systemName: "flame")
                .font(.system(size: 20, weight: .regular))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(Circle().fill(.white.opacity(0.10)))

            Text(isToday ? "کالری سوخته‌شده برنامه تمرینی روزانه" : "کالری سوخته‌شده برنامه تمرینی این روز")
                .font(GampetooFont.font(size: 16, weight: .bold))
                .foregroundStyle(.white)
                .padding(.top, 12)

            Text(ActivityFormat.fa(calories))
                .font(GampetooFont.font(size: 30, weight: .bold))
                .foregroundStyle(.white)
                .padding(.top, 4)

            Text("کالری")
                .font(GampetooFont.font(size: 14))
                .foregroundStyle(.white.opacity(0.6))
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(20)
        .gampetooGlassPanel(cornerRadius: 24)
    }

    private func remove(_ id: String) {
        guard let username else { return }
        ActivityLogEngine(store: store.kvStore).removeActivityEntry(id: id, username: username)
        store.notifyMutation(baseKey: SyncKeys.activityLog)
        store.notifyMutation(baseKey: SyncKeys.activityLogEntries)
    }

    /// Pull today's Apple Health steps/active calories into the activity log (web: App.tsx foreground sync).
    private func syncAppleHealth() async {
        await GampetooHealthManager.shared.syncFromAppleHealth(store: store)
    }
}

enum ActivityFormat {
    /// `toFaDigits(number)` — Persian digits, no grouping, integers without a fraction.
    static func fa(_ value: Double) -> String {
        let text = value == value.rounded() ? String(Int(value)) : String(value)
        return DateUtility.toPersianDigits(text)
    }
}

// MARK: - OtherActivitiesCard

private struct OtherActivitiesCard: View {
    let manualCalories: Double
    let entries: [ActivityNoteEntry]
    let onAdd: () -> Void
    let onRemove: (String) -> Void

    @State private var expanded = false
    @State private var listHeight: CGFloat = 0

    private static let spring = Animation.spring(response: 0.351, dampingFraction: 0.894)

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button { withAnimation(Self.spring) { expanded.toggle() } } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("سایر فعالیت‌ها")
                            .font(GampetooFont.font(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                        Text(manualCalories > 0 ? "\(ActivityFormat.fa(manualCalories)) کالری ثبت‌شده" : "چیزی ثبت نشده")
                            .font(GampetooFont.font(size: 14))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading) // RTL root: leading == right (text-right)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(.isButton)

                Button(action: onAdd) {
                    Image(systemName: "plus")
                        .font(.system(size: 20, weight: .regular))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .gampetooGlassAction(cornerRadius: 100)
                        .contentShape(Circle())
                }
                .buttonStyle(GampetooPressScaleStyle())
                .accessibilityLabel("افزودن فعالیت")
            }
            .padding(20)

            if expanded && !entries.isEmpty {
                list
                    .frame(height: min(listHeight, 256) + 16, alignment: .top)
                    .clipped()
                    .transition(.opacity)
            }

            if !entries.isEmpty {
                Button { withAnimation(Self.spring) { expanded.toggle() } } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(.white.opacity(0.6))
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                }
                .buttonStyle(GampetooPressScaleStyle(scale: 0.98))
                .accessibilityLabel(expanded ? "بستن فعالیت‌ها" : "نمایش فعالیت‌ها")
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .gampetooGlassPanel(cornerRadius: 16)
    }

    private var list: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 8) {
                ForEach(entries, id: \.id) { entry in
                    HStack(spacing: 8) {
                        Text(entry.note.isEmpty ? "فعالیت بدون یادداشت" : entry.note)
                            .font(GampetooFont.font(size: 14))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        Text("\(ActivityFormat.fa(entry.calories)) کالری")
                            .font(GampetooFont.font(size: 12))
                            .foregroundStyle(.white.opacity(0.7))
                            .fixedSize()

                        Button { onRemove(entry.id) } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 14))
                                .foregroundStyle(.white.opacity(0.4))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("حذف فعالیت")
                    }
                    .padding(12)
                    .gampetooGlassChip(cornerRadius: 12)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
            .background(
                GeometryReader { geo in
                    Color.clear.preference(key: ListHeightKey.self, value: geo.size.height - 16)
                }
            )
        }
        .onPreferenceChange(ListHeightKey.self) { listHeight = $0 }
    }
}

private struct ListHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
