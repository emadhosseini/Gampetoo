import SwiftUI
import GampetooCore

/// Port of `WorkoutPickerModal.tsx`: browses the workout taxonomy tree to assign a program day's workout.
/// First level also offers "🚶 استراحت" (rest, `onPick(nil)`). Cards with nothing selectable behind them show
/// blurred with "فعلاً تمرینی برای این وجود نداره". The path resets on every presentation.
///
/// Full-size overlay: `.overlay { WorkoutPickerSheet(isPresented: $pickerOpen) { workoutId in ... } }`.
/// `onPick` receives the workout id, or `nil` for a rest day; the sheet closes itself afterwards.
public struct WorkoutPickerSheet: View {
    @Binding var isPresented: Bool
    let onPick: (String?) -> Void

    public init(isPresented: Binding<Bool>, onPick: @escaping (String?) -> Void) {
        self._isPresented = isPresented
        self.onPick = onPick
    }

    public var body: some View {
        Color.clear
            .gampetooModal(isPresented: $isPresented) {
                WorkoutPickerCard(onPick: { id in
                    onPick(id)
                    isPresented = false
                }, close: { isPresented = false })
            }
            .allowsHitTesting(isPresented)
    }
}

private struct WorkoutPickerCard: View {
    let onPick: (String?) -> Void
    let close: () -> Void

    @Environment(GampetooStore.self) private var store
    @State private var path: [String] = []

    private var roots: [WorkoutTaxonomyNode] { SeedDataLoader.shared.workoutTaxonomy }
    private var node: WorkoutTaxonomyNode? {
        path.isEmpty ? nil : WorkoutTaxonomyBrowser.findNode(path: path, in: roots)
    }
    private var nodes: [WorkoutTaxonomyNode] {
        path.isEmpty ? roots : (node?.isLeaf == false ? (node?.children ?? []) : [])
    }
    private var title: String { path.isEmpty ? "انتخاب برنامه تمرینی" : (node?.title ?? "") }

    private func hasContent(_ workoutId: String) -> Bool {
        (store.workoutEngine.getWorkout(id: workoutId, username: store.currentUsername ?? "")?.groups.count ?? 0) > 0
    }

    private enum Cell: Identifiable {
        case rest
        case node(WorkoutTaxonomyNode)
        var id: String {
            switch self {
            case .rest: return "__rest"
            case .node(let n): return n.id
            }
        }
    }

    private var cells: [Cell] {
        (path.isEmpty ? [Cell.rest] : []) + nodes.map(Cell.node)
    }

    var body: some View {
        VStack(spacing: 16) {
            ZStack {
                Text(title)
                    .font(GampetooFont.font(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, path.isEmpty ? 0 : 44)
                if !path.isEmpty {
                    HStack {
                        Spacer()
                        Button {
                            path.removeLast()
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 18))
                                .foregroundStyle(.white)
                                .frame(width: 36, height: 36)
                                .gampetooGlassChip(cornerRadius: 18)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("بازگشت")
                    }
                    .environment(\.layoutDirection, .leftToRight) // `right-0` is physical
                }
            }

            VStack(spacing: 12) {
                ForEach(Array(stride(from: 0, to: cells.count, by: 2)), id: \.self) { start in
                    HStack(spacing: 12) {
                        ForEach(cells[start..<min(start + 2, cells.count)]) { cell in
                            cellView(cell)
                        }
                        if start + 1 >= cells.count { Color.clear.frame(maxWidth: .infinity) }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }

            TrainingGhostButton(title: "بستن", action: close)
        }
    }

    @ViewBuilder private func cellView(_ cell: Cell) -> some View {
        switch cell {
        case .rest:
            PickerCard(icon: "🚶", title: "استراحت", disabled: false) { onPick(nil) }
        case .node(let child):
            PickerCard(
                icon: child.icon, title: child.title,
                disabled: !WorkoutTaxonomyBrowser.hasSelectableContent(child, hasContent: hasContent)
            ) {
                if !child.isLeaf {
                    path.append(child.id)
                } else {
                    onPick(child.workoutId)
                }
            }
        }
    }
}

/// `PickerCard`: wide short glass-panel card (rounded-2xl, p-3), emoji 20pt + 12pt bold title.
private struct PickerCard: View {
    let icon: String
    let title: String
    let disabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(icon).font(.system(size: 20))
                Text(title)
                    .font(GampetooFont.font(size: 12, weight: .bold))
                    .lineSpacing(1)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .gampetooGlassPanel(cornerRadius: 16)
            .overlay {
                if disabled {
                    ZStack {
                        RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.ultraThinMaterial)
                        RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.black.opacity(0.25))
                        Text("فعلاً تمرینی برای این وجود نداره")
                            .font(GampetooFont.font(size: 12, weight: .medium))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                            .padding(8)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }
}
