import SwiftUI
import GampetooCore

public extension MacroStanding {
    /// `STANDING_COLOR` (calorieEngine.ts) / the `.protein-ring-*` colors.
    var color: Color {
        switch self {
        case .under: return GampetooColors.proteinUnder
        case .near: return GampetooColors.proteinNear
        case .reached: return GampetooColors.proteinReached
        case .over: return GampetooColors.proteinOver
        }
    }
}

/// Which of the four macros a ring/target refers to.
public enum MacroKind: CaseIterable, Hashable {
    case protein, carbs, fat, fiber

    var label: String {
        switch self {
        case .protein: return "پروتئین"
        case .carbs: return "کربوهیدرات"
        case .fat: return "چربی"
        case .fiber: return "فیبر"
        }
    }
}

/// Port of `MacroTotalsGrid.tsx`: four single-column capsules (`glass-chip glass-static rounded-full px-1.5 py-1.5`,
/// `grid-cols-4 gap-1`), each with label (10pt white/60), value (12pt bold) and an optional "از N" target (9pt white/40).
/// A standing draws the iOS `.protein-ring-*` border (1.5pt @82% + 0.5pt halo + soft glow).
///
/// - Parameters:
///   - totals: consumed grams per macro.
///   - standings: per-macro ring; omit/nil while that macro has no target.
///   - targets: per-macro gram target shown under the value; omit/nil/0 to hide.
public struct MacroTotalsGrid: View {
    public let totals: DayMacroTotals
    public var standings: [MacroKind: MacroStanding] = [:]
    public var targets: [MacroKind: Double] = [:]

    public init(totals: DayMacroTotals, standings: [MacroKind: MacroStanding] = [:], targets: [MacroKind: Double] = [:]) {
        self.totals = totals
        self.standings = standings
        self.targets = targets
    }

    private func value(_ k: MacroKind) -> Double {
        switch k {
        case .protein: return totals.protein
        case .carbs: return totals.carbs
        case .fat: return totals.fat
        case .fiber: return totals.fiber
        }
    }

    public var body: some View {
        HStack(spacing: 4) {
            ForEach(MacroKind.allCases, id: \.self) { kind in
                capsule(kind)
            }
        }
    }

    private func capsule(_ kind: MacroKind) -> some View {
        let standing = standings[kind]
        let target = targets[kind]
        return VStack(spacing: 0) {
            Text(kind.label)
                .font(GampetooFont.font(size: 10, weight: .regular))
                .foregroundStyle(Color.white.opacity(0.6))
                .lineLimit(1)
            Text(QuickAddSupport.faNumber(value(kind)))
                .font(GampetooFont.font(size: 12, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
            if let target, target != 0 {
                Text("از \(QuickAddSupport.faNumber(target))")
                    .font(GampetooFont.font(size: 9, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.4))
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 6)
        .padding(.vertical, 6)
        .gampetooGlassChip(cornerRadius: 100)
        .overlay {
            if let standing {
                let c = standing.color
                Capsule().strokeBorder(c.opacity(0.82), lineWidth: 1.5)
                    .shadow(color: c.opacity(0.35), radius: 5)
                Capsule().inset(by: -0.5).stroke(c.opacity(0.35), lineWidth: 0.5)
            }
        }
    }
}
