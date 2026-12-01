import SwiftUI
import GampetooCore

/// Training Calendar / Program Builder matching `src/pages/ProgramBuilderPage.tsx`.
public struct ProgramBuilderView: View {
    @Environment(GampetooStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var draftDays: [WorkoutDay] = []
    @State private var startDate: Date = Date()
    @State private var savedBanner = false

    private var username: String { store.currentUsername ?? "" }

    private let workoutOptions: [(id: String?, title: String, activity: ActivityType)] = [
        ("push", "پوش", .workout),
        ("pull", "پول", .workout),
        ("legs", "پا", .workout),
        ("upper", "بالاتنه", .workout),
        ("lower", "پایین‌تنه", .workout),
        ("full_body", "فول بادی", .workout),
        ("cardio", "هوازی", .workout),
        (nil, "استراحت / پیاده‌روی", .walk),
    ]

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // Start Date Card
                    VStack(alignment: .leading, spacing: 10) {
                        Text("تاریخ شروع برنامه")
                            .font(GampetooFont.font(size: 14, weight: .bold))
                            .foregroundStyle(GampetooColors.avocadoYellow)

                        DatePicker("تاریخ شروع", selection: $startDate, displayedComponents: .date)
                            .datePickerStyle(.compact)
                            .labelsHidden()
                            .tint(GampetooColors.avocadoYellow)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .gampetooGlassPanel(cornerRadius: 22)

                    // Cycle Days List
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("روزهای چرخه (\(DateUtility.toPersianDigits("\(draftDays.count)")) روز)")
                                .font(GampetooFont.font(size: 15, weight: .bold))
                                .foregroundStyle(.white)
                            Spacer()
                            Button {
                                GampetooHaptics.light()
                                draftDays.append(WorkoutDay(
                                    id: UUID().uuidString.lowercased(),
                                    workoutId: "push",
                                    title: "پوش",
                                    activity: .workout
                                ))
                            } label: {
                                Label("افزودن روز", systemImage: "plus.circle.fill")
                                    .font(GampetooFont.font(size: 13, weight: .bold))
                                    .foregroundStyle(GampetooColors.avocadoYellow)
                            }
                            .buttonStyle(.plain)
                        }

                        if draftDays.isEmpty {
                            Text("هنوز روزی در چرخه برنامه تعریف نشده است.")
                                .font(GampetooFont.font(size: 13.5, weight: .regular))
                                .foregroundStyle(Color.white.opacity(0.68))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 20)
                        } else {
                            ForEach(Array(draftDays.enumerated()), id: \.element.id) { idx, day in
                                HStack(spacing: 10) {
                                    Text("روز \(DateUtility.toPersianDigits("\(idx + 1)"))")
                                        .font(GampetooFont.font(size: 13, weight: .bold))
                                        .foregroundStyle(GampetooColors.avocadoYellow)
                                        .frame(width: 48, alignment: .leading)

                                    Menu {
                                        ForEach(workoutOptions, id: \.title) { opt in
                                            Button(opt.title) {
                                                GampetooHaptics.selection()
                                                draftDays[idx].workoutId = opt.id
                                                draftDays[idx].title = opt.title
                                                draftDays[idx].activity = opt.activity
                                            }
                                        }
                                    } label: {
                                        HStack {
                                            Image(systemName: day.activity == .workout ? "dumbbell.fill" : "figure.walk")
                                                .font(.system(size: 13))
                                                .foregroundStyle(day.activity == .workout ? GampetooColors.avocadoYellow : .cyan)
                                            Text(day.title)
                                                .font(GampetooFont.font(size: 14, weight: .semibold))
                                                .foregroundStyle(.white)
                                            Spacer()
                                            Image(systemName: "chevron.up.chevron.down")
                                                .font(.system(size: 11))
                                                .foregroundStyle(Color.white.opacity(0.55))
                                        }
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 10)
                                        .gampetooGlassChip(cornerRadius: 12)
                                    }

                                    Button {
                                        GampetooHaptics.light()
                                        draftDays.remove(at: idx)
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.system(size: 14))
                                            .foregroundStyle(GampetooColors.proteinUnder)
                                            .frame(width: 34, height: 34)
                                            .gampetooGlassChip(cornerRadius: 12)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .padding(16)
                    .gampetooGlassPanel(cornerRadius: 24)

                    // Save Button
                    Button {
                        saveProgram()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: savedBanner ? "checkmark.circle.fill" : "square.and.arrow.down")
                            Text(savedBanner ? "ذخیره شد ✅" : "ذخیره تقویم تمرینی")
                                .font(GampetooFont.font(size: 15.5, weight: .bold))
                        }
                        .foregroundStyle(savedBanner ? GampetooColors.avocadoLime : GampetooColors.avocadoYellow)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .gampetooGlassAction(cornerRadius: 18)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
            }
            .background(GampetooMeshBackground())
            .navigationTitle("تقویم تمرینی")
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
            let program = store.programEngine.getActiveProgram(username: username)
            draftDays = program.workout.days
            if let parsed = DateUtility.isoToLocalDate(program.startDate) {
                startDate = parsed
            }
        }
    }

    private func saveProgram() {
        var program = store.programEngine.getActiveProgram(username: username)
        program.startDate = DateUtility.toLocalDateString(startDate)
        program.workout.days = draftDays
        store.programEngine.updateProgram(program, username: username, trackAsUserEdit: true)
        GampetooHaptics.success()
        withAnimation { savedBanner = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            withAnimation { savedBanner = false }
        }
    }
}
