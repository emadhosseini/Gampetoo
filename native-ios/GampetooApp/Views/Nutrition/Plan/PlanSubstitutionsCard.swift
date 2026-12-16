import SwiftUI
import GampetooCore

/// Port of `SubstitutionsCard.tsx`: collapsed "🔄 جایگزین‌های غذایی" card; opened it shows a search field
/// ("جستجوی غذا برای دیدن جایگزین‌هاش...") and the groups (bold title + "• food" lines) in a list capped at
/// 304pt (`max-h-76`) that scrolls inside the card. Matching: word-prefix or substring on title/foods.
public struct PlanSubstitutionsCard: View {
    public let substitutions: [FoodSubstitution]
    @State private var isOpen = false
    @State private var query = ""
    @State private var listHeight: CGFloat = 0

    public init(substitutions: [FoodSubstitution]) {
        self.substitutions = substitutions
    }

    public var body: some View {
        let visible = PlanTabSupport.filterSubstitutions(substitutions, query: query)
        return VStack(spacing: 0) {
            PlanCollapsibleHeader(icon: "🔄", title: "جایگزین‌های غذایی", isOpen: isOpen) { isOpen.toggle() }

            if isOpen {
                VStack(spacing: 12) {
                    searchField

                    if visible.isEmpty {
                        Text("جایگزینی پیدا نشد.")
                            .font(GampetooFont.font(size: 14, weight: .regular))
                            .foregroundStyle(.white)
                            .padding(.vertical, 12)
                            .frame(maxWidth: .infinity)
                    } else {
                        ScrollView(.vertical, showsIndicators: true) {
                            VStack(alignment: .leading, spacing: 20) {
                                ForEach(visible, id: \.title) { group in
                                    VStack(alignment: .leading, spacing: 0) {
                                        Text(group.title)
                                            .font(GampetooFont.font(size: 16, weight: .bold))
                                            .foregroundStyle(.white)
                                            .padding(.bottom, 8)
                                        VStack(alignment: .leading, spacing: 4) {
                                            ForEach(group.foods, id: \.self) { food in
                                                Text("• \(food)")
                                                    .font(GampetooFont.font(size: 16, weight: .regular))
                                                    .foregroundStyle(.white)
                                                    .frame(maxWidth: .infinity, alignment: .leading)
                                            }
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                            .padding(.trailing, 4) // `pl-1` (physical left under RTL)
                            .background(GeometryReader { g in Color.clear.preference(key: PlanListHeightKey.self, value: g.size.height) })
                        }
                        .onPreferenceChange(PlanListHeightKey.self) { listHeight = $0 }
                        .frame(height: listHeight > 0 ? min(listHeight, 304) : 304)
                        .scrollBounceBehavior(.basedOnSize)
                    }
                }
                .padding(.top, 16)
            }
        }
        .padding(10)
        .gampetooGlassPanel(cornerRadius: 16)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            TextField("", text: $query, prompt: Text("جستجوی غذا برای دیدن جایگزین‌هاش...").foregroundColor(Color.white.opacity(0.5)))
                .font(GampetooFont.font(size: 14, weight: .regular))
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity)
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.6))
                        .frame(width: 16, height: 16)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("پاک کردن")
            }
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.6))
                .frame(width: 16, height: 16)
                .padding(.trailing, 4) // `ml-1`
        }
        .padding(8)
        .gampetooGlassChip(cornerRadius: 12)
    }
}

private struct PlanListHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
