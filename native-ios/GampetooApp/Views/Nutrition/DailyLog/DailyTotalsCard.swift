import SwiftUI
import GampetooCore

/// Port of `DailyTotalsCard.tsx`: the day added up across `slots`, at the top of the meal log.
/// `glass-panel glass-static rounded-2xl p-2`: one baseline row (label | calories | "از target") above the macro capsules.
///
/// Reads storage on every render and observes `store.revision`, so no `version` prop is needed.
///
/// - Parameters:
///   - slots: slots to sum (the page passes every slot, hidden ones included).
///   - dateISO: day to total (`yyyy-MM-dd`).
///   - isToday: switches the label between "مجموع امروز" and "مجموع این روز".
public struct DailyTotalsCard: View {
    @Environment(GampetooStore.self) private var store

    public let slots: [MealSlot]
    public var dateISO: String = DateUtility.todayLocalISO()
    public var isToday: Bool = true

    public init(slots: [MealSlot], dateISO: String = DateUtility.todayLocalISO(), isToday: Bool = true) {
        self.slots = slots
        self.dateISO = dateISO
        self.isToday = isToday
    }

    public var body: some View {
        _ = store.revision
        let username = store.currentUsername ?? ""
        let engine = store.makeDailyLogEngine()
        let totals = engine.totals(slotIds: slots.map(\.id), dateISO: dateISO, username: username)

        // Manual protein target wins; with neither it nor a logged weight the protein ring is left off.
        let weight = WeightEngine(store: store.kvStore).getLatestWeight(username: username)
        let macroTargets = engine.macroTargets(username: username)
        let proteinTarget = engine.effectiveProteinTarget(username: username, weightKg: weight)

        // Protein and fiber have no upper limit; carbs and fat do.
        var standings: [MacroKind: MacroStanding] = [:]
        var targets: [MacroKind: Double] = [:]
        if let p = proteinTarget {
            standings[.protein] = .standing(grams: totals.protein, target: p, hasUpperLimit: false)
            targets[.protein] = p
        }
        if let c = macroTargets.carbs {
            standings[.carbs] = .standing(grams: totals.carbs, target: c, hasUpperLimit: true)
            targets[.carbs] = c
        }
        if let f = macroTargets.fat {
            standings[.fat] = .standing(grams: totals.fat, target: f, hasUpperLimit: true)
            targets[.fat] = f
        }
        if let f = macroTargets.fiber {
            standings[.fiber] = .standing(grams: totals.fiber, target: f, hasUpperLimit: false)
            targets[.fiber] = f
        }

        let calorieTarget = engine.calorieTarget(username: username).flatMap { $0 != 0 ? $0 : nil }
        let calorieColor = calorieTarget.map {
            MacroStanding.standing(grams: totals.calories, target: $0, hasUpperLimit: true).color
        } ?? Color.white

        return VStack(spacing: 0) {
            // Both side items are flex-1 so the calorie total lands dead center.
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(isToday ? "مجموع امروز" : "مجموع این روز")
                    .font(GampetooFont.font(size: 12, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.6))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)

                (Text(QuickAddSupport.faNumber(totals.calories))
                    .font(GampetooFont.font(size: 16, weight: .bold))
                    .foregroundColor(calorieColor)
                 + Text(" ")
                    .font(GampetooFont.font(size: 16, weight: .bold))
                 + Text("کالری")
                    .font(GampetooFont.font(size: 12, weight: .regular))
                    .foregroundColor(Color.white.opacity(0.6)))
                    .lineLimit(1)
                    .fixedSize()

                Text(calorieTarget.map { "از \(QuickAddSupport.faNumber($0))" } ?? "")
                    .font(GampetooFont.font(size: 10, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.5))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(.horizontal, 4)

            MacroTotalsGrid(totals: totals, standings: standings, targets: targets)
                .padding(.top, 6)
        }
        .padding(8)
        .gampetooGlassPanel(cornerRadius: 16)
    }
}

extension GampetooStore {
    /// A `DailyLogEngine` whose writes mark the synced key as changed and bump `revision` (`notifyMutation`).
    @MainActor func makeDailyLogEngine() -> DailyLogEngine {
        DailyLogEngine(store: kvStore, programEngine: programEngine) { [weak self] _, baseKey in
            Task { @MainActor in self?.notifyMutation(baseKey: baseKey) }
        }
    }
}
