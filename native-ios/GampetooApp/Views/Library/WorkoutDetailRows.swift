import SwiftUI
import GampetooCore

private let red300 = Color(red: 252 / 255, green: 165 / 255, blue: 165 / 255)
private let red400 = Color(red: 248 / 255, green: 113 / 255, blue: 113 / 255)

private func fa(_ n: Int) -> String { DateUtility.toPersianDigits(String(n)) }

/// framer-motion `{ type: "spring", stiffness: 320, damping: 32 }`.
let libraryDrawerSpring = Animation.interpolatingSpring(stiffness: 320, damping: 32)

private struct LibraryDivider: View {
    var body: some View { Rectangle().fill(Color.white.opacity(0.10)).frame(height: 1) }
}

private struct LibraryStepper: View {
    let value: Int
    var iconSize: CGFloat = 16
    var fontSize: CGFloat = 14
    var padding: CGFloat = 6
    var cornerRadius: CGFloat = 12
    let minusLabel: String
    let plusLabel: String
    let onMinus: () -> Void
    let onPlus: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            button("minus", minusLabel, onMinus)
            Spacer(minLength: 0)
            Text(fa(value))
                .font(GampetooFont.font(size: fontSize, weight: .bold))
                .foregroundStyle(.white)
            Spacer(minLength: 0)
            button("plus", plusLabel, onPlus)
        }
        .padding(padding)
        .gampetooSelectorPill(cornerRadius: cornerRadius)
    }

    private func button(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button {
            GampetooHaptics.light()
            action()
        } label: {
            Image(systemName: icon)
                .font(.system(size: iconSize * 0.85, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: iconSize, height: iconSize)
                .padding(padding)
                .contentShape(Rectangle())
                .padding(-padding)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// lucide `Unlink2` stand-in: SF `link` with a diagonal stroke.
private struct LibraryUnlinkIcon: View {
    var body: some View {
        Image(systemName: "link")
            .font(.system(size: 12, weight: .semibold))
            .overlay(Capsule().frame(width: 15, height: 1.2).rotationEffect(.degrees(-45)))
    }
}

/// `ExerciseEditRow`: collapsed row (name, note, superset line, link / note / toggle) with the sets-reps drawer.
/// Optional closures mirror the web's optional props (nil hides the control).
struct LibraryExerciseEditRow: View {
    let exercise: Exercise
    let isWarmupWorkout: Bool
    let note: String
    var partnerNames: [String] = []
    let onUpdate: ((inout Exercise) -> Void) -> Void
    let onOpenNote: () -> Void
    var onOpenSuperset: (() -> Void)?
    var onUnlinkSuperset: (() -> Void)?
    var onDuplicate: (() -> Void)?
    var onDeleteDuplicate: (() -> Void)?

    @State private var expanded = false

    private var inSuperset: Bool { !partnerNames.isEmpty }
    private var canExpand: Bool { !isWarmupWorkout }
    private var isDuplicate: Bool { SupersetEngine.isDuplicateExerciseId(exercise.id) }
    private var isPyramid: Bool { WorkoutDraftEditing.isPyramid(exercise) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button {
                    guard canExpand else { return }
                    withAnimation(libraryDrawerSpring) { expanded.toggle() }
                } label: {
                    title.contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if !isWarmupWorkout, let onOpenSuperset {
                    circle(icon: "link", active: inSuperset, idle: Color.white.opacity(0.8),
                           label: inSuperset ? "مدیریت سوپرست" : "سوپرست با حرکت دیگر", action: onOpenSuperset)
                }
                if !isWarmupWorkout {
                    circle(icon: "note.text", active: !note.isEmpty, idle: .white,
                           label: note.isEmpty ? "افزودن یادداشت برای این حرکت در این پلن" : "ویرایش یادداشت این حرکت در این پلن",
                           action: onOpenNote)
                }
                GampetooLimeToggle(isOn: exercise.enabled) {
                    let next = !exercise.enabled
                    onUpdate { $0.enabled = next }
                }
            }

            if canExpand && expanded {
                drawer.transition(.opacity)
            }
        }
        .padding(10)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .gampetooGlassPanel(cornerRadius: 16)
        .overlay {
            if inSuperset {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(GampetooColors.avocadoYellow.opacity(0.35), lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 2) {
            (Text(exercise.name).font(GampetooFont.font(size: 14, weight: .bold)).foregroundColor(.white)
                + Text(exercise.nameEn.map { "  \($0)" } ?? "")
                    .font(GampetooFont.font(size: 10)).foregroundColor(Color.white.opacity(0.4)))
                .multilineTextAlignment(.leading)
            if !isWarmupWorkout && !note.isEmpty {
                Text(note)
                    .font(GampetooFont.font(size: 11, weight: .medium))
                    .foregroundStyle(GampetooColors.avocadoYellow.opacity(0.85))
                    .lineLimit(1)
            }
            if inSuperset {
                HStack(spacing: 4) {
                    Image(systemName: "bolt").font(.system(size: 10))
                    Text("سوپرست با \(partnerNames.joined(separator: " + "))")
                        .font(GampetooFont.font(size: 10.5, weight: .semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(GampetooColors.avocadoYellow)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func circle(icon: String, active: Bool, idle: Color, label: String, action: @escaping () -> Void) -> some View {
        let glyph = Image(systemName: icon)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(active ? GampetooColors.avocadoYellow : idle)
            .frame(width: 32, height: 32)
        Button {
            GampetooHaptics.light()
            action()
        } label: {
            if active {
                glyph.background(Circle().fill(GampetooColors.avocadoYellow.opacity(0.2))).contentShape(Circle())
            } else {
                glyph.gampetooGlassChip(cornerRadius: 16).contentShape(Circle())
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func replace(_ transform: @escaping (Exercise) -> Exercise) {
        onUpdate { $0 = transform($0) }
    }

    private var drawer: some View {
        VStack(spacing: 10) {
            LibraryDivider()
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    fieldLabel("ست")
                    LibraryStepper(
                        value: exercise.sets, minusLabel: "کم کردن ست", plusLabel: "زیاد کردن ست",
                        onMinus: { if exercise.sets > 1 { replace { WorkoutDraftEditing.settingSetCount($0, to: $0.sets - 1) } } },
                        onPlus: { replace { WorkoutDraftEditing.settingSetCount($0, to: $0.sets + 1) } })
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if !isPyramid {
                    VStack(alignment: .leading, spacing: 6) {
                        fieldLabel(exercise.unit == .seconds ? "ثانیه" : exercise.unit == .minutes ? "دقیقه" : "تکرار")
                        LibraryStepper(
                            value: exercise.reps, minusLabel: "کم کردن تکرار", plusLabel: "زیاد کردن تکرار",
                            onMinus: {
                                let step = WorkoutDraftEditing.repsStep(exercise)
                                guard exercise.reps > step else { return }
                                onUpdate { $0.reps -= step }
                            },
                            onPlus: {
                                let step = WorkoutDraftEditing.repsStep(exercise)
                                onUpdate { $0.reps += step }
                            })
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                }
            }

            if exercise.unit != .seconds && exercise.unit != .minutes {
                LibraryDivider()
                HStack {
                    fieldLabel("تکرار متغیر برای هر ست (هرمی)")
                    Spacer()
                    GampetooLimeToggle(isOn: isPyramid) {
                        withAnimation(libraryDrawerSpring) { replace(WorkoutDraftEditing.togglingPyramid) }
                    }
                }
            }

            if isPyramid {
                let reps = exercise.repsPerSet ?? []
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    ForEach(Array(reps.enumerated()), id: \.offset) { index, rep in
                        VStack(spacing: 4) {
                            Text("ست \(fa(index + 1))")
                                .font(GampetooFont.font(size: 10))
                                .foregroundStyle(Color.white.opacity(0.5))
                            LibraryStepper(
                                value: rep, iconSize: 12, fontSize: 12, padding: 4, cornerRadius: 8,
                                minusLabel: "کم کردن تکرار ست \(fa(index + 1))",
                                plusLabel: "زیاد کردن تکرار ست \(fa(index + 1))",
                                onMinus: { replace { WorkoutDraftEditing.settingRep($0, at: index, to: rep - 1) } },
                                onPlus: { replace { WorkoutDraftEditing.settingRep($0, at: index, to: rep + 1) } })
                        }
                    }
                }
            }

            if onOpenSuperset != nil || onDuplicate != nil || (isDuplicate && onDeleteDuplicate != nil) {
                LibraryDivider()
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        if let onOpenSuperset {
                            action(Image(systemName: "link"), inSuperset ? "تغییر سوپرست" : "سوپرست با حرکت دیگر",
                                   color: GampetooColors.avocadoYellow, fill: true, onOpenSuperset)
                        }
                        if inSuperset, let onUnlinkSuperset {
                            action(LibraryUnlinkIcon(), "جدا کردن", color: red300, fill: false, onUnlinkSuperset)
                        }
                    }
                    HStack(spacing: 8) {
                        if let onDuplicate {
                            action(Image(systemName: "plus.square.on.square"), "افزودن نسخه دیگر", color: .white, fill: true, onDuplicate)
                        }
                        if isDuplicate, let onDeleteDuplicate {
                            action(Image(systemName: "trash"), "حذف نسخه", color: red400, fill: false, onDeleteDuplicate)
                        }
                    }
                }
            }
        }
        .padding(.top, 10)
    }

    private func fieldLabel(_ text: String) -> some View {
        Text(text)
            .font(GampetooFont.font(size: 12, weight: .medium))
            .foregroundStyle(Color.white.opacity(0.6))
    }

    private func action<I: View>(_ icon: I, _ title: String, color: Color, fill: Bool, _ run: @escaping () -> Void) -> some View {
        Button {
            GampetooHaptics.light()
            run()
        } label: {
            HStack(spacing: fill ? 6 : 4) {
                icon.font(.system(size: 12, weight: .semibold))
                Text(title).font(GampetooFont.font(size: 11, weight: .semibold)).lineLimit(1)
            }
            .foregroundStyle(color)
            .padding(.horizontal, 10).padding(.vertical, 8)
            .frame(maxWidth: fill ? .infinity : nil)
            .gampetooGlassChip(cornerRadius: 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// `WarmupGroupRow`: title expands to the group's moves, toggle on the end.
struct LibraryWarmupGroupRow: View {
    let group: WarmupGroup
    let onToggle: () -> Void

    @State private var expanded = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button {
                    withAnimation(libraryDrawerSpring) { expanded.toggle() }
                } label: {
                    Text(group.title)
                        .font(GampetooFont.font(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                GampetooLimeToggle(isOn: group.enabled, onChange: onToggle)
            }
            if expanded {
                VStack(spacing: 6) {
                    LibraryDivider().padding(.bottom, 4)
                    ForEach(group.exercises) { exercise in
                        Text(exercise.name)
                            .font(GampetooFont.font(size: 14))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .gampetooGlassChip(cornerRadius: 8)
                    }
                }
                .padding(.top, 10)
                .transition(.opacity)
            }
        }
        .padding(10)
        .gampetooGlassPanel(cornerRadius: 16)
    }
}
