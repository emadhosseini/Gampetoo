import SwiftUI
import GampetooCore

/// Port of `WorkoutSummary.tsx`: glass panel (rounded-3xl, p-5) with "حرکت" (exercises) and "ست" (sets)
/// counts side by side (first on the right under RTL).
///
/// `WorkoutSummaryView(exercises: 5, sets: 15)`
public struct WorkoutSummaryView: View {
    public let exercises: Int
    public let sets: Int

    public init(exercises: Int, sets: Int) {
        self.exercises = exercises
        self.sets = sets
    }

    public var body: some View {
        HStack(alignment: .top) {
            stat(label: "حرکت", value: exercises)
            Spacer(minLength: 0)
            stat(label: "ست", value: sets)
        }
        .padding(20)
        .gampetooGlassPanel(cornerRadius: 24)
    }

    private func stat(label: String, value: Int) -> some View {
        VStack(spacing: 4) {
            Text(label)
                .font(GampetooFont.font(size: 14))
                .opacity(0.7)
            Text(TrainingFa.digits(value))
                .font(GampetooFont.font(size: 24, weight: .bold))
        }
        .foregroundStyle(.white)
    }
}
