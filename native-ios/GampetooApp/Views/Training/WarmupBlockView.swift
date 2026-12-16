import SwiftUI
import GampetooCore

/// Shared header of both warmup cards: bold title + rotating chevron (`flex w-full items-center justify-between gap-2`).
private struct WarmupBlockHeader: View {
    let title: String
    let compact: Bool
    let open: Bool
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 8) {
                Text(title)
                    .font(GampetooFont.font(size: compact ? 14 : 18, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.down")
                    .font(.system(size: compact ? 14 : 17, weight: .semibold))
                    .foregroundStyle(Color(red: 228 / 255, green: 228 / 255, blue: 231 / 255)) // zinc-200
                    .rotationEffect(.degrees(open ? 180 : 0))
                    .animation(.easeOut(duration: 0.15), value: open)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// `li.glass-chip rounded-xl px-4 py-3 text-sm text-white`
private struct WarmupExerciseChip: View {
    let name: String
    var body: some View {
        Text(name)
            .font(GampetooFont.font(size: 14, weight: .regular))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .gampetooGlassChip(cornerRadius: 12)
    }
}

/// Port of `WarmupBlock.tsx` (general warmup list; `glass-panel rounded-3xl p-4`, `p-3` when compact).
///
/// `WarmupBlockView(exercises: WarmupEngine.generalWarmupExercises(from: library), title: "🔥 گرم کردن عمومی",
///                  compact: true, open: $warmupOpen)`
/// - `exercises`: enabled exercises of the `"warmup"` workout; renders nothing when empty.
/// - `compact`: p-3 / 14pt title / 14pt chevron (used side by side with `SpecializedWarmupBlockView` in a 2-column grid, gap 12).
/// - `open`: shared with the specialized block so tapping either card opens both (state lives in the page).
public struct WarmupBlockView: View {
    let exercises: [Exercise]
    let title: String
    let compact: Bool
    @Binding var open: Bool

    public init(exercises: [Exercise], title: String = "🔥 گرم کردن عمومی", compact: Bool = false, open: Binding<Bool>) {
        self.exercises = exercises
        self.title = title
        self.compact = compact
        self._open = open
    }

    public var body: some View {
        if !exercises.isEmpty {
            VStack(spacing: 0) {
                WarmupBlockHeader(title: title, compact: compact, open: open) { open.toggle() }
                if open {
                    VStack(spacing: 8) {
                        ForEach(exercises) { WarmupExerciseChip(name: $0.name) }
                    }
                    .padding(.top, 16)
                }
            }
            .padding(compact ? 12 : 16)
            .frame(maxHeight: .infinity, alignment: .top) // grid items stretch to row height on web
            .gampetooGlassPanel(cornerRadius: 24)
        }
    }
}

/// Port of `SpecializedWarmupBlock.tsx` (per-workout-type warmup: groups with titles + exercise chips).
///
/// `SpecializedWarmupBlockView(title: "🎯 \(warmup.title)", groups: engine.enabledGroups(workoutType:username:), compact: true, open: $warmupOpen)`
/// Renders nothing when `groups` is empty. Group title: 12pt bold white, mb 8; groups spaced 16.
public struct SpecializedWarmupBlockView: View {
    let title: String
    let groups: [WarmupGroup]
    let compact: Bool
    @Binding var open: Bool

    public init(title: String, groups: [WarmupGroup], compact: Bool = false, open: Binding<Bool>) {
        self.title = title
        self.groups = groups
        self.compact = compact
        self._open = open
    }

    public var body: some View {
        if !groups.isEmpty {
            VStack(spacing: 0) {
                WarmupBlockHeader(title: title, compact: compact, open: open) { open.toggle() }
                if open {
                    VStack(spacing: 16) {
                        ForEach(groups) { group in
                            VStack(spacing: 8) {
                                Text(group.title)
                                    .font(GampetooFont.font(size: 12, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                VStack(spacing: 8) {
                                    ForEach(group.exercises) { WarmupExerciseChip(name: $0.name) }
                                }
                            }
                        }
                    }
                    .padding(.top, 16)
                }
            }
            .padding(compact ? 12 : 16)
            .frame(maxHeight: .infinity, alignment: .top) // grid items stretch to row height on web
            .gampetooGlassPanel(cornerRadius: 24)
        }
    }
}
