import SwiftUI
import GampetooCore

private struct PickerListHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// The dashed-glass trigger button of `ExerciseSearchPicker.tsx` (`glass-chip w-full rounded-full px-3 py-2.5 text-sm`).
public struct ExerciseSearchPickerButton: View {
    let label: String
    let action: () -> Void

    public init(label: String = "جست‌وجو از تمرین‌های دیگه", action: @escaping () -> Void) {
        self.label = label
        self.action = action
    }

    public var body: some View {
        Button {
            GampetooHaptics.light()
            action()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.white.opacity(0.6))
                Text(label)
                    .font(GampetooFont.font(size: 14, weight: .medium))
                    .foregroundStyle(.white)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 12).padding(.vertical, 10)
            .gampetooGlassChip(cornerRadius: 999)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Modal body of `ExerciseSearchPicker.tsx`: catalogue-wide search with muscle-group chips.
/// Present inside `.gampetooModal(isPresented:) { ExerciseSearchPickerSheet(...) }`; query, filter and the
/// "just added" counters reset with every presentation.
///
/// - `existingIds`: ids already in the plan. With `allowDuplicates` they show a count and stay tappable,
///   otherwise they are disabled with a checkmark.
public struct ExerciseSearchPickerSheet: View {
    let label: String
    let catalogue: [Exercise]
    let existingIds: [String]
    let allowDuplicates: Bool
    let onPick: (Exercise) -> Void
    let onClose: () -> Void

    @State private var query = ""
    @State private var groupFilter: String?
    @State private var justAdded: [String] = []
    @State private var listHeight: CGFloat = 0

    public init(
        label: String = "جست‌وجو از تمرین‌های دیگه",
        catalogue: [Exercise],
        existingIds: [String],
        allowDuplicates: Bool = false,
        onPick: @escaping (Exercise) -> Void,
        onClose: @escaping () -> Void
    ) {
        self.label = label
        self.catalogue = catalogue
        self.existingIds = existingIds
        self.allowDuplicates = allowDuplicates
        self.onPick = onPick
        self.onClose = onClose
    }

    private var counts: [String: Int] {
        // The parent's `existingIds` already grows as picks land in the draft; `justAdded` mirrors the web's counter.
        (existingIds + justAdded).reduce(into: [:]) { $0[SupersetEngine.baseExerciseId($1), default: 0] += 1 }
    }

    public var body: some View {
        let results = SupersetEngine.catalogueResults(catalogue: catalogue, groupFilter: groupFilter, query: query)
        let counts = self.counts
        VStack(spacing: 12) {
            Text(label)
                .font(GampetooFont.font(size: 16, weight: .bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15))
                    .foregroundStyle(Color.white.opacity(0.6))
                TextField("", text: $query, prompt: Text("نام حرکت (فارسی یا انگلیسی)...").foregroundColor(Color.white.opacity(0.5)))
                    .font(GampetooFont.font(size: 14))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.leading)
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

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(SupersetEngine.canonicalGroups) { item in
                        let selected = groupFilter == item.id
                        Button {
                            GampetooHaptics.selection()
                            groupFilter = selected ? nil : item.id
                        } label: {
                            Text(item.title)
                                .font(GampetooFont.font(size: 12, weight: .medium))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12).padding(.vertical, 6)
                                .background(Capsule().fill(GampetooColors.avocadoYellow.opacity(selected ? 0.12 : 0)))
                                .gampetooGlassChip(cornerRadius: 999)
                                .overlay(Capsule().strokeBorder(GampetooColors.avocadoYellow.opacity(selected ? 0.9 : 0), lineWidth: 1.5))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 4)
            }

            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 6) {
                    if results.isEmpty {
                        Text("حرکتی پیدا نشد.")
                            .font(GampetooFont.font(size: 14))
                            .foregroundStyle(Color.white.opacity(0.5))
                            .padding(.vertical, 24)
                    }
                    ForEach(results) { exercise in
                        row(exercise, count: counts[SupersetEngine.baseExerciseId(exercise.id)] ?? 0)
                    }
                }
                .padding(.horizontal, 4)
                .background(GeometryReader { Color.clear.preference(key: PickerListHeightKey.self, value: $0.size.height) })
            }
            .onPreferenceChange(PickerListHeightKey.self) { listHeight = $0 }
            .frame(height: min(max(listHeight, 60), UIScreen.main.bounds.height * 0.85 - 260))

            DashedCloseButton(action: onClose)
        }
        // The modal card pads 24pt; the web card here is `p-4` (16pt).
        .padding(-8)
    }

    private func row(_ exercise: Exercise, count: Int) -> some View {
        let added = count > 0
        let disabled = !allowDuplicates && added
        let subtitle = [
            SupersetEngine.resolveGroupMeta(exercise).title,
            exercise.equipment,
            allowDuplicates && added ? "\(DateUtility.toPersianDigits(String(count))) بار اضافه شده" : nil,
        ].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")

        return Button {
            GampetooHaptics.light()
            justAdded.append(exercise.id)
            onPick(exercise)
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    (Text(exercise.name).font(GampetooFont.font(size: 14, weight: .semibold)).foregroundColor(.white)
                        + Text(exercise.nameEn.map { "  \($0)" } ?? "")
                            .font(GampetooFont.font(size: 10)).foregroundColor(Color.white.opacity(0.4)))
                        .lineLimit(1)
                    Text(subtitle)
                        .font(GampetooFont.font(size: 10))
                        .foregroundStyle(Color.white.opacity(0.4))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                badge(disabled: disabled, added: added)
            }
            .padding(10)
            .contentShape(Rectangle())
            .gampetooGlassChip(cornerRadius: 16)
            .opacity(disabled ? 0.5 : 1)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }

    @ViewBuilder private func badge(disabled: Bool, added: Bool) -> some View {
        let icon = Image(systemName: disabled ? "checkmark" : "plus").font(.system(size: 13, weight: .bold))
        if disabled {
            icon.foregroundStyle(GampetooColors.avocadoLime)
                .frame(width: 28, height: 28)
                .background(Circle().fill(GampetooColors.avocadoLime.opacity(0.2)))
        } else if added && allowDuplicates {
            icon.foregroundStyle(GampetooColors.avocadoYellow)
                .frame(width: 28, height: 28)
                .background(Circle().fill(GampetooColors.avocadoYellow.opacity(0.2)))
        } else {
            icon.foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .gampetooGlassAction(cornerRadius: 14)
        }
    }
}
