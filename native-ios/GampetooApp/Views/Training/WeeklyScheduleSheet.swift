import SwiftUI
import GampetooCore

/// Port of the modal half of `WeeklyScheduleModal.tsx` ("تقویم هفته"): a read-only 10-day preview
/// (3 days back, 7 ahead) of the program cycle with done / missed markers.
/// Full-size overlay, place at the tab root and drive with the same flag as `WeeklyScheduleButton`:
/// `.overlay { WeeklyScheduleSheet(isPresented: $scheduleOpen) }`.
public struct WeeklyScheduleSheet: View {
    @Binding var isPresented: Bool
    @Environment(GampetooStore.self) private var store

    public init(isPresented: Binding<Bool>) {
        self._isPresented = isPresented
    }

    public var body: some View {
        Color.clear
            .gampetooModal(isPresented: $isPresented) {
                WeeklyScheduleCard(close: { isPresented = false })
            }
            .allowsHitTesting(isPresented)
    }
}

private struct WeeklyScheduleCard: View {
    let close: () -> Void
    @Environment(GampetooStore.self) private var store
    @State private var rows: [WeeklyScheduleRow] = []
    @State private var appeared = false

    var body: some View {
        VStack(spacing: 16) {
            VStack(spacing: 4) {
                Text("تقویم هفته")
                    .font(GampetooFont.font(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                Text("برنامه‌ی ۳ روز قبل تا ۷ روز آینده")
                    .font(GampetooFont.font(size: 12))
                    .foregroundStyle(.white.opacity(0.5))
            }

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 8) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        WeeklyScheduleRowView(row: row)
                            .opacity(appeared ? 1 : 0)
                            .offset(y: appeared ? 0 : 8)
                            .animation(.easeOut(duration: 0.25).delay(Double(index) * 0.03), value: appeared)
                    }
                }
                .padding(.horizontal, 4)
            }
            .frame(maxHeight: UIScreen.main.bounds.height * 0.6)
            .padding(.horizontal, -4)

            TrainingGhostButton(title: "بستن", action: close)
        }
        .onAppear {
            let username = store.currentUsername ?? ""
            let builder = WeeklyScheduleBuilder(
                programEngine: store.programEngine, workoutEngine: store.workoutEngine,
                names: WorkoutPlanNames(store: store.kvStore))
            rows = builder.rows(
                username: username,
                calendar: store.nutritionEngine.getCalendarPreference(username: username))
            DispatchQueue.main.async { appeared = true }
        }
    }
}

private struct WeeklyScheduleRowView: View {
    let row: WeeklyScheduleRow

    private static let lime = GampetooColors.avocadoLime
    private static let red = Color(red: 248 / 255, green: 113 / 255, blue: 113 / 255) // red-400

    var body: some View {
        HStack(spacing: 12) {
            // Day number tile
            Text(row.dayNumber)
                .font(GampetooFont.font(size: 16, weight: .bold))
                .foregroundStyle(row.isToday ? GampetooColors.avocadoYellow : .white)
                .frame(width: 44, height: 44)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(row.isToday ? GampetooColors.avocadoYellow.opacity(0.20) : Color.white.opacity(0.10))
                )

            VStack(alignment: .leading, spacing: 0) {
                titleText.lineLimit(1)
                subtitleText.lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Image(systemName: row.isWorkout ? "dumbbell" : "figure.walk")
                .font(.system(size: 16))
                .foregroundStyle(iconColor)
                .frame(width: 36, height: 36)
                .background(Circle().fill(iconBackground))
        }
        .padding(14)
        .background(rowBackground)
        .overlay(ring)
        .opacity(row.isPast && !row.isToday ? 0.5 : 1)
    }

    private var titleText: Text {
        var t = Text(row.title)
            .font(GampetooFont.font(size: 14, weight: .bold))
            .foregroundColor(.white)
        if let v = row.variantName {
            t = t + Text(" (\(v))")
                .font(GampetooFont.font(size: 12))
                .foregroundColor(.white.opacity(0.5))
        }
        return t
    }

    private var subtitleText: Text {
        var t = Text(row.weekdayName + (row.isToday ? " · امروز" : ""))
            .font(GampetooFont.font(size: 12))
            .foregroundColor(.white.opacity(0.5))
        if row.done {
            t = t + Text(" · انجام دادی ✓").font(GampetooFont.font(size: 12)).foregroundColor(Self.lime)
        }
        if row.missed {
            t = t + Text(" · انجام نشد").font(GampetooFont.font(size: 12)).foregroundColor(Self.red)
        }
        return t
    }

    private var iconColor: Color {
        !row.started ? .white.opacity(0.3) : (row.isWorkout ? Self.lime : .white.opacity(0.6))
    }

    private var iconBackground: Color {
        !row.started ? .white.opacity(0.05) : (row.isWorkout ? Self.lime.opacity(0.15) : .white.opacity(0.10))
    }

    @ViewBuilder private var rowBackground: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        if row.isToday {
            // .glass-selected: white/22% + 1.5px white/55% ring
            shape.fill(Color.white.opacity(0.22))
                .overlay(shape.strokeBorder(Color.white.opacity(0.55), lineWidth: 1.5))
        } else {
            Color.clear.gampetooGlassChip(cornerRadius: 16)
        }
    }

    @ViewBuilder private var ring: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        if row.done {
            shape.strokeBorder(Self.lime.opacity(0.70), lineWidth: 1)
        } else if row.missed {
            shape.strokeBorder(Self.red.opacity(0.70), lineWidth: 1)
        }
    }
}
