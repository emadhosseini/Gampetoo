import SwiftUI
import GampetooCore

/// Port of `src/components/nutrition/WeeklyDatePicker.tsx` (iOS styling: rounded-full chip + Liquid Glass calendar grid).
/// Renders the date chip, the optional "back to today" banner and the calendar modal.
/// The modal is attached with `.gampetooModal`, so host this view where the overlay may fill the tab.
struct GampetooWeeklyDatePicker<Trailing: View>: View {
    @Binding var selectedDate: String
    let trailing: Trailing

    @Environment(GampetooStore.self) private var store
    @State private var open = false

    init(selectedDate: Binding<String>, @ViewBuilder trailing: () -> Trailing) {
        self._selectedDate = selectedDate
        self.trailing = trailing()
    }

    private var preference: CalendarPreference {
        _ = store.revision
        guard let username = store.currentUsername else { return .jalali }
        return store.nutritionEngine.getCalendarPreference(username: username)
    }

    var body: some View {
        let today = DateUtility.todayLocalISO()
        let isToday = selectedDate == today

        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    GampetooHaptics.light()
                    withAnimation(.easeOut(duration: 0.2)) { open = true }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "calendar")
                            .font(.system(size: 14, weight: .regular))
                            .foregroundStyle(GampetooColors.avocadoYellow.opacity(0.8))
                        Text(isToday ? "امروز" : DateUtility.formatShortDate(selectedDate, preference: preference))
                            .font(GampetooFont.font(size: 12, weight: .medium))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .gampetooGlassChip(cornerRadius: 100)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)

                trailing
            }

            if !isToday {
                Button {
                    GampetooHaptics.selection()
                    selectedDate = today
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.system(size: 14))
                        Text("داری روز دیگه‌ای رو می‌بینی — برای برگشت به امروز بزن")
                            .font(GampetooFont.font(size: 12, weight: .medium))
                            .multilineTextAlignment(.center)
                    }
                    .foregroundStyle(GampetooColors.avocadoYellow)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(GampetooColors.avocadoYellow.opacity(0.15), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .overlay {
            Color.clear
                .gampetooModal(isPresented: $open) {
                    GampetooCalendarGrid(
                        selectedDate: selectedDate,
                        preference: preference,
                        onPick: { selectedDate = $0 },
                        onClose: { open = false }
                    )
                }
                .allowsHitTesting(open)
        }
    }
}

extension GampetooWeeklyDatePicker where Trailing == EmptyView {
    init(selectedDate: Binding<String>) {
        self.init(selectedDate: selectedDate) { EmptyView() }
    }
}

/// `IosCalendarGrid` — month grid supporting Jalali (Saturday-first) and Gregorian (Sunday-first).
struct GampetooCalendarGrid: View {
    let selectedDate: String
    let preference: CalendarPreference
    let onPick: (String) -> Void
    let onClose: () -> Void

    @State private var cursor: Date

    init(selectedDate: String, preference: CalendarPreference, onPick: @escaping (String) -> Void, onClose: @escaping () -> Void) {
        self.selectedDate = selectedDate
        self.preference = preference
        self.onPick = onPick
        self.onClose = onClose
        let cal = Self.makeCalendar(preference)
        let base = DateUtility.isoToLocalDate(selectedDate) ?? Date()
        let comps = cal.dateComponents([.year, .month], from: base)
        _cursor = State(initialValue: cal.date(from: comps) ?? base)
    }

    private static func makeCalendar(_ preference: CalendarPreference) -> Calendar {
        var cal = Calendar(identifier: preference == .jalali ? .persian : .gregorian)
        cal.timeZone = .current
        cal.locale = Locale(identifier: "fa_IR")
        return cal
    }

    private var cal: Calendar { Self.makeCalendar(preference) }
    private var weekdays: [String] {
        preference == .gregorian ? ["ی", "د", "س", "چ", "پ", "ج", "ش"] : ["ش", "ی", "د", "س", "چ", "پ", "ج"]
    }

    private var monthTitle: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "fa_IR")
        f.calendar = cal
        f.dateFormat = "LLLL"
        let year = cal.component(.year, from: cursor)
        return "\(f.string(from: cursor)) \(DateUtility.toPersianDigits(String(year)))"
    }

    private struct Cell: Identifiable {
        let id: String
        let day: Int?
        let iso: String?
    }

    private var cells: [Cell] {
        let cal = self.cal
        let days = cal.range(of: .day, in: .month, for: cursor)?.count ?? 30
        let weekday = cal.component(.weekday, from: cursor) // 1 = Sunday ... 7 = Saturday
        let leading = preference == .gregorian ? weekday - 1 : weekday % 7
        var out: [Cell] = (0..<leading).map { Cell(id: "blank-\($0)", day: nil, iso: nil) }
        for day in 1...days {
            var comps = cal.dateComponents([.year, .month], from: cursor)
            comps.day = day
            if let date = cal.date(from: comps) {
                let iso = DateUtility.toLocalDateString(date)
                out.append(Cell(id: iso, day: day, iso: iso))
            }
        }
        return out
    }

    private func shiftMonth(_ delta: Int) {
        GampetooHaptics.light()
        if let next = cal.date(byAdding: .month, value: delta, to: cursor) {
            let comps = cal.dateComponents([.year, .month], from: next)
            cursor = cal.date(from: comps) ?? next
        }
    }

    var body: some View {
        let todayIso = DateUtility.todayLocalISO()
        let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

        VStack(spacing: 0) {
            Capsule().fill(.white.opacity(0.25)).frame(width: 40, height: 4).padding(.bottom, 12)

            HStack(spacing: 8) {
                Text(monthTitle)
                    .font(GampetooFont.font(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    if selectedDate != todayIso {
                        Button {
                            GampetooHaptics.selection()
                            onPick(todayIso)
                            onClose()
                        } label: {
                            Text("امروز")
                                .font(GampetooFont.font(size: 12, weight: .bold))
                                .foregroundStyle(GampetooColors.avocadoYellow)
                                .padding(.horizontal, 12).padding(.vertical, 6)
                                .gampetooGlassChip(cornerRadius: 100)
                        }
                        .buttonStyle(.plain)
                    }
                    navButton(system: "chevron.right", label: "ماه قبل") { shiftMonth(-1) }
                    navButton(system: "chevron.left", label: "ماه بعد") { shiftMonth(1) }
                }
            }
            .padding(.bottom, 16)

            LazyVGrid(columns: columns, spacing: 0) {
                ForEach(weekdays, id: \.self) { label in
                    Text(label)
                        .font(GampetooFont.font(size: 11, weight: .bold))
                        .foregroundStyle(.white.opacity(0.45))
                        .padding(.vertical, 4)
                }
            }
            .padding(.bottom, 8)

            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(cells) { cell in
                    if let day = cell.day, let iso = cell.iso {
                        dayButton(day: day, iso: iso, todayIso: todayIso)
                    } else {
                        Color.clear.frame(height: 40)
                    }
                }
            }

            Button {
                onClose()
            } label: {
                Text("بستن")
                    .font(GampetooFont.font(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .gampetooGlassAction(cornerRadius: 16)
            }
            .buttonStyle(GampetooPressScaleStyle(scale: 0.98))
            .padding(.top, 20)
        }
    }

    private func navButton(system: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: system)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .gampetooGlassChip(cornerRadius: 100)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func dayButton(day: Int, iso: String, todayIso: String) -> some View {
        let isSelected = iso == selectedDate
        let isTodayCell = iso == todayIso
        return Button {
            GampetooHaptics.selection()
            onPick(iso)
            onClose()
        } label: {
            ZStack {
                if isSelected {
                    Circle().fill(GampetooColors.avocadoYellow)
                        .shadow(color: GampetooColors.avocadoYellow.opacity(0.35), radius: 9)
                } else if isTodayCell {
                    Circle().fill(.white.opacity(0.10))
                    Circle().strokeBorder(GampetooColors.avocadoYellow.opacity(0.6), lineWidth: 1)
                }
                Text(DateUtility.toPersianDigits(String(day)))
                    .font(GampetooFont.font(size: 14, weight: isSelected || isTodayCell ? .bold : .medium))
                    .foregroundStyle(isSelected ? GampetooColors.forest950 : (isTodayCell ? GampetooColors.avocadoYellow : .white))
                if isTodayCell && !isSelected {
                    Circle().fill(GampetooColors.avocadoYellow).frame(width: 4, height: 4)
                        .frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 4)
                }
            }
            .frame(width: 40, height: 40)
            .contentShape(Circle())
        }
        .buttonStyle(GampetooPressScaleStyle(scale: 0.9))
        .frame(maxWidth: .infinity)
    }
}
