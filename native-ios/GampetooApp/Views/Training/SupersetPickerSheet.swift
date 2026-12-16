import SwiftUI
import GampetooCore

private let zinc = Color.white
private let red300 = Color(red: 252 / 255, green: 165 / 255, blue: 165 / 255)
private let red500 = Color(red: 239 / 255, green: 68 / 255, blue: 68 / 255)

private struct ListHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// Port of `SupersetPickerModal.tsx`: link an exercise into a superset with another exercise of today's plan
/// or with any movement of the catalogue (added and paired in one tap).
///
/// Present it inside the app modal: 
/// ```swift
/// .gampetooModal(isPresented: $showPicker) {
///     SupersetPickerSheet(source: ex, planExercises: enabledPlanExercises,
///                         catalogue: SupersetEngine.flattenCatalogue(store.workoutEngine.getLibrary(username: u)),
///                         note: { notes.note(workoutId: w, variantId: v, exerciseId: $0, username: u) },
///                         onClose: { showPicker = false },
///                         onPairExisting: { id in groups = SupersetEngine.pairExisting(sourceId: ex.id, targetId: id, in: groups) },
///                         onPairFromCatalogue: { c in groups = SupersetEngine.pairFromCatalogue(sourceId: ex.id, catalogueExercise: c, in: groups) },
///                         onUnlink: { id in groups = SupersetEngine.unlink(exerciseId: id, in: groups) })
/// }
/// ```
/// - `planExercises`: other *enabled* exercises of the plan (source may be included; it is filtered out).
/// - `note`: closure returning the per-plan note of an exercise id ("" = none) — see `ExerciseNoteReader`.
/// - Each pair/unlink-all action calls its callback and then `onClose` (like web `handleClose`); the per-partner
///   unlink button only calls `onUnlink`.
/// - `GampetooModalOverlay` pads its content 24pt while the web card is `p-4` (16): this view offsets 8pt so the net is 16.
public struct SupersetPickerSheet: View {
    enum Tab { case plan, catalogue }

    let source: Exercise
    let planExercises: [Exercise]
    let catalogue: [Exercise]
    let note: (String) -> String
    let onClose: () -> Void
    let onPairExisting: (String) -> Void
    let onPairFromCatalogue: (Exercise) -> Void
    let onUnlink: (String) -> Void

    @State private var tab: Tab = .plan
    @State private var query = ""
    @State private var groupFilter: String?
    @State private var listHeight: CGFloat = 0

    public init(
        source: Exercise,
        planExercises: [Exercise],
        catalogue: [Exercise],
        note: @escaping (String) -> String = { _ in "" },
        onClose: @escaping () -> Void,
        onPairExisting: @escaping (String) -> Void,
        onPairFromCatalogue: @escaping (Exercise) -> Void,
        onUnlink: @escaping (String) -> Void
    ) {
        self.source = source
        self.planExercises = planExercises
        self.catalogue = catalogue
        self.note = note
        self.onClose = onClose
        self.onPairExisting = onPairExisting
        self.onPairFromCatalogue = onPairFromCatalogue
        self.onUnlink = onUnlink
    }

    private var partners: [Exercise] { SupersetEngine.currentPartners(source: source, planExercises: planExercises) }
    private var others: [Exercise] { SupersetEngine.otherPlanExercises(source: source, planExercises: planExercises, query: query) }
    private var results: [Exercise] { SupersetEngine.catalogueResults(catalogue: catalogue, groupFilter: groupFilter, query: query) }

    private func close() {
        query = ""; groupFilter = nil; tab = .plan
        onClose()
    }

    public var body: some View {
        VStack(spacing: 12) {
            header
            if !partners.isEmpty { partnersBox }
            tabs
            searchField
            if tab == .catalogue { groupChips }
            list
            Button(action: close) {
                Text("بستن")
                    .font(GampetooFont.font(size: 16, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.30), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(GampetooPressScaleStyle(scale: 0.98))
        }
        .padding(.horizontal, -8)
        .padding(.vertical, -8)
        .multilineTextAlignment(.leading)
    }

    // MARK: Sections

    private var header: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "bolt.fill").font(.system(size: 13))
                Text("سوپرست").font(GampetooFont.font(size: 12, weight: .bold))
            }
            .foregroundStyle(GampetooColors.avocadoYellow)
            .padding(.horizontal, 12).padding(.vertical, 4)
            .background(Capsule().fill(GampetooColors.avocadoYellow.opacity(0.15)))
            .padding(.bottom, 4)

            Text(source.name)
                .font(GampetooFont.font(size: 16, weight: .bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
            Text("حرکتی که می‌خوای با این حرکت سوپرست بشه انتخاب کن")
                .font(GampetooFont.font(size: 12, weight: .regular))
                .foregroundStyle(Color.white.opacity(0.55))
                .multilineTextAlignment(.center)
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
    }

    private var partnersBox: some View {
        VStack(spacing: 6) {
            HStack {
                Text("متصل در این سوپرست:")
                    .font(GampetooFont.font(size: 11, weight: .bold))
                    .foregroundStyle(GampetooColors.avocadoYellow)
                Spacer(minLength: 8)
                Button {
                    onUnlink(source.id)
                    close()
                } label: {
                    HStack(spacing: 4) {
                        UnlinkGlyph(size: 12)
                        Text("جدا کردن این حرکت").font(GampetooFont.font(size: 11, weight: .bold))
                    }
                    .foregroundStyle(red300)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Capsule().fill(red500.opacity(0.15)))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 4)

            ForEach(partners) { partner in
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(partner.name)
                            .font(GampetooFont.font(size: 12, weight: .bold))
                            .foregroundStyle(.white).lineLimit(1)
                        let n = note(partner.id)
                        if !n.isEmpty {
                            Text(n).font(GampetooFont.font(size: 10, weight: .regular))
                                .foregroundStyle(GampetooColors.avocadoYellow.opacity(0.8)).lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Button { onUnlink(partner.id) } label: {
                        UnlinkGlyph(size: 13)
                            .foregroundStyle(red300)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(Color.white.opacity(0.10)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("جدا کردن \(partner.name)")
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .gampetooGlassChip(cornerRadius: 12)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(GampetooColors.avocadoYellow.opacity(0.08))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(GampetooColors.avocadoYellow.opacity(0.25), lineWidth: 1))
        )
    }

    private var tabs: some View {
        HStack(spacing: 0) {
            tabButton("حرکات همین روز (\(others.count))", .plan)
            tabButton("از کل کتابخانه", .catalogue)
        }
        .padding(4)
        .gampetooGlassChip(cornerRadius: 999)
    }

    private func tabButton(_ title: String, _ value: Tab) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.15)) { tab = value }
        } label: {
            Text(title)
                .font(GampetooFont.font(size: 12, weight: .bold))
                .foregroundStyle(tab == value ? GampetooColors.avocadoYellow : Color.white.opacity(0.65))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(Capsule().fill(tab == value ? Color.white.opacity(0.18) : .clear))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 15))
                .foregroundStyle(Color.white.opacity(0.6))
            TextField("", text: $query, prompt: Text("جستجوی حرکت...").foregroundColor(Color.white.opacity(0.5)))
                .font(GampetooFont.font(size: 14, weight: .regular))
                .foregroundStyle(.white)
                .tint(GampetooColors.avocadoYellow)
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.6))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("پاک کردن")
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .gampetooGlassChip(cornerRadius: 999)
    }

    private var groupChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(SupersetEngine.canonicalGroups) { item in
                    let selected = groupFilter == item.id
                    Button {
                        groupFilter = selected ? nil : item.id
                    } label: {
                        Text(item.title)
                            .font(GampetooFont.font(size: 12, weight: .medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(
                                Capsule().fill(selected ? GampetooColors.avocadoYellow.opacity(0.12) : .clear)
                            )
                            .gampetooGlassChip(cornerRadius: 999)
                            .overlay(Capsule().strokeBorder(GampetooColors.avocadoYellow.opacity(selected ? 0.9 : 0), lineWidth: 1.5))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 4)
        }
    }

    private var list: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 6) {
                if tab == .plan { planRows } else { catalogueRows }
            }
            .padding(.horizontal, 4)
            .background(GeometryReader { Color.clear.preference(key: ListHeightKey.self, value: $0.size.height) })
        }
        .onPreferenceChange(ListHeightKey.self) { listHeight = $0 }
        .frame(height: min(max(listHeight, 1), 300))
    }

    @ViewBuilder private var planRows: some View {
        if others.isEmpty {
            VStack(spacing: 8) {
                Text("حرکت فعال دیگری در این روز برای سوپرست نیست.")
                    .font(GampetooFont.font(size: 12, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.55))
                    .multilineTextAlignment(.center)
                Button { tab = .catalogue } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "plus").font(.system(size: 13, weight: .bold))
                        Text("انتخاب حرکت جدید از کتابخانه").font(GampetooFont.font(size: 12, weight: .bold))
                    }
                    .foregroundStyle(GampetooColors.avocadoYellow)
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .gampetooGlassAction(cornerRadius: 999)
                }
                .buttonStyle(GampetooPressScaleStyle())
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 20)
        } else {
            ForEach(others) { ex in
                Button {
                    onPairExisting(ex.id)
                    close()
                } label: {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(ex.name).font(GampetooFont.font(size: 14, weight: .bold))
                                .foregroundStyle(.white).lineLimit(1)
                            let n = note(ex.id)
                            if !n.isEmpty {
                                Text(n).font(GampetooFont.font(size: 10, weight: .regular))
                                    .foregroundStyle(GampetooColors.avocadoYellow.opacity(0.8)).lineLimit(1)
                            }
                            if ex.supersetGroupId != nil {
                                Text("در سوپرست دیگری است (ادغام می‌شود)")
                                    .font(GampetooFont.font(size: 10, weight: .regular))
                                    .foregroundStyle(Color.white.opacity(0.45))
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        actionCircle(systemName: "link", partner: false)
                    }
                    .padding(10)
                    .contentShape(Rectangle())
                    .gampetooGlassChip(cornerRadius: 16)
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder private var catalogueRows: some View {
        if results.isEmpty {
            Text("حرکتی پیدا نشد.")
                .font(GampetooFont.font(size: 14, weight: .regular))
                .foregroundStyle(Color.white.opacity(0.5))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
        } else {
            ForEach(results) { ex in
                let isPartner = partners.contains { $0.id == ex.id }
                let sub = [SupersetEngine.resolveGroupMeta(ex).title, ex.equipment].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                Button {
                    onPairFromCatalogue(ex)
                    close()
                } label: {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 0) {
                            (Text(ex.name).font(GampetooFont.font(size: 14, weight: .bold)).foregroundColor(.white)
                                + Text(ex.nameEn.map { "  \($0)" } ?? "")
                                    .font(GampetooFont.font(size: 10, weight: .regular)).foregroundColor(Color.white.opacity(0.4)))
                                .lineLimit(1)
                            Text(sub).font(GampetooFont.font(size: 10, weight: .regular))
                                .foregroundStyle(Color.white.opacity(0.4))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        actionCircle(systemName: isPartner ? "checkmark" : "plus", partner: isPartner)
                    }
                    .padding(10)
                    .contentShape(Rectangle())
                    .gampetooGlassChip(cornerRadius: 16)
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// `h-7 w-7 rounded-full` — lime tint when already a partner, else `glass-action` with yellow icon.
    @ViewBuilder private func actionCircle(systemName: String, partner: Bool) -> some View {
        if partner {
            Image(systemName: systemName).font(.system(size: 13, weight: .bold))
                .foregroundStyle(GampetooColors.avocadoLime)
                .frame(width: 28, height: 28)
                .background(Circle().fill(GampetooColors.avocadoLime.opacity(0.2)))
        } else {
            Image(systemName: systemName).font(.system(size: 13, weight: .bold))
                .foregroundStyle(GampetooColors.avocadoYellow)
                .frame(width: 28, height: 28)
                .gampetooGlassAction(cornerRadius: 14)
        }
    }
}

/// lucide `Unlink2` stand-in: a chain link struck through.
private struct UnlinkGlyph: View {
    let size: CGFloat
    var body: some View {
        Image(systemName: "link")
            .font(.system(size: size, weight: .semibold))
            .overlay(
                Capsule().frame(width: size * 1.15, height: 1.5)
                    .rotationEffect(.degrees(-45))
                    .blendMode(.destinationOut)
            )
            .compositingGroup()
            .overlay(Capsule().frame(width: size * 1.15, height: 1.2).rotationEffect(.degrees(-45)))
    }
}
