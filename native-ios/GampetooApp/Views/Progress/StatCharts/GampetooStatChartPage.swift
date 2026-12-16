import SwiftUI
import UIKit
import GampetooCore

/// Port of `StatChartPage.tsx`: the shared chart detail page (top glass panel with header, range pills, headline,
/// date-range line and a pannable chart; `content` scrolls below it with `px-5 pb-5 pt-4`, 16pt spacing).
///
/// - `bleedTop: true` (web `BLEED_TOP_ROUTES`): the page ignores the top safe area so the panel starts at y = 0;
///   the panel pads its own content by the window's top inset. Present it full-screen.
/// - `bleedTop: false`: the page stays below the safe area and the panel still adds its own `pt-safe`, as on the web.
///
/// `customChart` replaces the built-in line/bar chart (web `renderChart`); it fills the chart area.
/// History is passed in, so callers that read it in `body` (and touch `store.revision`) refresh automatically.
public struct GampetooStatChartPage<Content: View>: View {
    private let title: String
    private let unitLabel: String
    private let color: Color
    private let history: [DailyMetricEntry]
    private let minYStep: Double
    private let valuePrecision: Int
    private let onBack: () -> Void
    private let onAdd: (() -> Void)?
    private let addLabel: String?
    private let targetValue: Double?
    private let targetLabel: String
    private let missingDays: MissingDayMeaning
    private let chartType: StatChartKind
    private let signedBars: Bool
    private let negativeColor: Color
    private let customChart: (([StatBucket]) -> AnyView)?
    private let availableRanges: [StatRangeKey]?
    private let showSummary: Bool
    private let onRangeChange: ((StatRangeKey) -> Void)?
    private let summaryLabels: StatSummaryLabels?
    private let bleedTop: Bool
    private let content: () -> Content

    @Environment(GampetooStore.self) private var store
    @State private var range: StatRangeKey
    @State private var windowOffsetDays = 0
    @State private var dragStartOffset: Int?
    @State private var dragRejected = false
    @Namespace private var rangeNamespace

    public init(
        title: String,
        unitLabel: String,
        color: Color,
        history: [DailyMetricEntry],
        minYStep: Double,
        valuePrecision: Int = 1,
        onBack: @escaping () -> Void,
        onAdd: (() -> Void)? = nil,
        addLabel: String? = nil,
        targetValue: Double? = nil,
        targetLabel: String = "هدف",
        missingDays: MissingDayMeaning = .gap,
        chartType: StatChartKind = .line,
        signedBars: Bool = false,
        negativeColor: Color = Color(red: 248 / 255, green: 113 / 255, blue: 113 / 255),
        customChart: (([StatBucket]) -> AnyView)? = nil,
        defaultRange: StatRangeKey = .month,
        availableRanges: [StatRangeKey]? = nil,
        showSummary: Bool = true,
        onRangeChange: ((StatRangeKey) -> Void)? = nil,
        summaryLabels: StatSummaryLabels? = nil,
        bleedTop: Bool = true,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.unitLabel = unitLabel
        self.color = color
        self.history = history
        self.minYStep = minYStep
        self.valuePrecision = valuePrecision
        self.onBack = onBack
        self.onAdd = onAdd
        self.addLabel = addLabel
        self.targetValue = targetValue
        self.targetLabel = targetLabel
        self.missingDays = missingDays
        self.chartType = chartType
        self.signedBars = signedBars
        self.negativeColor = negativeColor
        self.customChart = customChart
        self.availableRanges = availableRanges
        self.showSummary = showSummary
        self.onRangeChange = onRangeChange
        self.summaryLabels = summaryLabels
        self.bleedTop = bleedTop
        self.content = content
        self._range = State(initialValue: defaultRange)
    }

    private static var windowSafeTop: CGFloat {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
        return (windows.first(where: \.isKeyWindow) ?? windows.first)?.safeAreaInsets.top ?? 0
    }

    private var isPannable: Bool { range == .week || range == .month }

    public var body: some View {
        GeometryReader { geo in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 0) {
                    // h-[58dvh] min-h-115
                    panel.frame(height: max(460, UIScreen.main.bounds.height * 0.58))

                    VStack(spacing: 16) { content() }
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 20)
                        .padding(.top, 16)
                        .padding(.bottom, 20 + 144) // page pb-5 + Layout `main` pb-36 (floating dock)
                }
                .frame(minHeight: geo.size.height, alignment: .top)
            }
        }
        .ignoresSafeArea(.container, edges: bleedTop ? .top : [])
        .environment(\.layoutDirection, .rightToLeft)
        .onAppear { onRangeChange?(range) }
    }

    private var panel: some View {
        _ = store.revision
        let username = store.currentUsername ?? ""
        let weekStartDay = StatWindow.weekStartDayNumber(store.nutritionEngine.getAppSettings(username: username).weekStart)
        let format = StatDateFormat(preference: store.nutritionEngine.getCalendarPreference(username: username))
        let points = StatWindow.chartPoints(
            history: history, range: range, windowOffsetDays: windowOffsetDays, weekStartDay: weekStartDay,
            missingDays: missingDays, format: format)
        let entries = StatWindow.entries(
            history: history, range: range, windowOffsetDays: windowOffsetDays, weekStartDay: weekStartDay)
        let summary = StatWindow.summaryValue(
            points: points, entries: entries, range: range, missingDays: missingDays, hasLabels: summaryLabels != nil)
        let dateLabel = StatWindow.dateRangeLabel(
            range: range, windowOffsetDays: windowOffsetDays, weekStartDay: weekStartDay, format: format)

        return VStack(spacing: 0) {
            header.padding(.top, 12)
            rangePills.padding(.top, 12)

            VStack(alignment: .leading, spacing: 0) {
                if showSummary {
                    Text(StatWindow.summaryLabel(range: range, missingDays: missingDays, labels: summaryLabels))
                        .font(GampetooFont.font(size: 12))
                        .foregroundStyle(.white.opacity(0.5))
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(summary.map { StatFormat.fixed($0, precision: valuePrecision) } ?? "—")
                            .font(GampetooFont.font(size: 24, weight: .bold))
                            .foregroundStyle(.white)
                        Text(unitLabel)
                            .font(GampetooFont.font(size: 14))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
                HStack(spacing: 8) {
                    Text(dateLabel)
                        .font(GampetooFont.font(size: 12))
                        .foregroundStyle(.white.opacity(0.5))
                    if windowOffsetDays > 0 {
                        Button { windowOffsetDays = 0 } label: {
                            Text("امروز")
                                .font(GampetooFont.font(size: 11, weight: .medium))
                                .foregroundStyle(GampetooColors.avocadoYellow)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .gampetooGlassChip(cornerRadius: 10)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 12)

            chartArea(points: points)
                .padding(.top, 8)
                .frame(maxHeight: .infinity)
        }
        .padding(.horizontal, 20)
        .padding(.top, Self.windowSafeTop)
        .padding(.bottom, 12)
        .background(FlushTopGlassPanel())
    }

    private var header: some View {
        ZStack {
            Text(title)
                .font(GampetooFont.font(size: 18, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 44)

            // RTL: the first child sits at the physical right (back), the last at the physical left (+).
            HStack {
                circleButton(system: "chevron.right", tint: .white, label: "بازگشت", action: onBack) // lucide ChevronRight
                Spacer(minLength: 0)
                if let onAdd {
                    circleButton(system: "plus", tint: GampetooColors.avocadoYellow, label: addLabel ?? "", action: onAdd) // lucide Plus
                }
            }
        }
        .frame(minHeight: 36)
    }

    private func circleButton(system: String, tint: Color, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: system)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 36, height: 36)
                .gampetooGlassChip(cornerRadius: 18)
                .contentShape(Circle())
        }
        .buttonStyle(GampetooPressScaleStyle())
        .accessibilityLabel(label)
    }

    private var rangePills: some View {
        let ranges = StatRangeKey.allCases.filter { availableRanges?.contains($0) ?? true }
        return HStack(spacing: 0) {
            ForEach(ranges, id: \.self) { r in
                Button {
                    withAnimation(.interpolatingSpring(stiffness: 380, damping: 32)) { range = r }
                    windowOffsetDays = 0
                    onRangeChange?(r)
                } label: {
                    Text(r.label)
                        .font(GampetooFont.font(size: 12, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background {
                            if range == r {
                                Capsule()
                                    .fill(Color.white.opacity(0.15))
                                    .matchedGeometryEffect(id: "selection", in: rangeNamespace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .gampetooGlassChip(cornerRadius: 20)
    }

    private func chartArea(points: [StatBucket]) -> some View {
        GeometryReader { geo in
            ZStack {
                if let customChart {
                    customChart(points)
                } else {
                    StatStandardChart(
                        points: points, range: range, kind: chartType,
                        axis: StatWindow.yAxis(
                            points: points, kind: chartType, signedBars: signedBars,
                            minYStep: minYStep, targetValue: targetValue),
                        color: color, negativeColor: negativeColor, signedBars: signedBars,
                        targetValue: targetValue, targetLabel: targetLabel,
                        unitLabel: unitLabel, valuePrecision: valuePrecision)
                }

                if !points.contains(where: { $0.value != nil }) {
                    Text("چیزی ثبت نشده")
                        .font(GampetooFont.font(size: 14))
                        .foregroundStyle(.white.opacity(0.5))
                        .allowsHitTesting(false)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
            .contentShape(Rectangle())
            .simultaneousGesture(panGesture(width: geo.size.width))
        }
    }

    private func panGesture(width: CGFloat) -> some Gesture {
        // Global space, so deltas are physical (left = negative) regardless of the RTL environment.
        DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .onChanged { value in
                guard isPannable, !dragRejected else { return }
                if dragStartOffset == nil {
                    // A mostly vertical drag belongs to the page's scroll view (web: touch-action pan-y).
                    guard abs(value.translation.width) > abs(value.translation.height) else {
                        dragRejected = true
                        return
                    }
                    dragStartOffset = windowOffsetDays
                }
                let next = StatWindow.panOffset(
                    range: range, startOffset: dragStartOffset ?? 0,
                    deltaX: Double(value.translation.width), pxPerDay: Double(width) / Double(range.days))
                if next != windowOffsetDays { windowOffsetDays = next }
            }
            .onEnded { _ in
                dragStartOffset = nil
                dragRejected = false
            }
    }
}

public extension GampetooStatChartPage where Content == EmptyView {
    /// A chart page with nothing below the panel.
    init(
        title: String,
        unitLabel: String,
        color: Color,
        history: [DailyMetricEntry],
        minYStep: Double,
        valuePrecision: Int = 1,
        onBack: @escaping () -> Void,
        onAdd: (() -> Void)? = nil,
        addLabel: String? = nil,
        targetValue: Double? = nil,
        targetLabel: String = "هدف",
        missingDays: MissingDayMeaning = .gap,
        chartType: StatChartKind = .line,
        signedBars: Bool = false,
        negativeColor: Color = Color(red: 248 / 255, green: 113 / 255, blue: 113 / 255),
        customChart: (([StatBucket]) -> AnyView)? = nil,
        defaultRange: StatRangeKey = .month,
        availableRanges: [StatRangeKey]? = nil,
        showSummary: Bool = true,
        onRangeChange: ((StatRangeKey) -> Void)? = nil,
        summaryLabels: StatSummaryLabels? = nil,
        bleedTop: Bool = true
    ) {
        self.init(
            title: title, unitLabel: unitLabel, color: color, history: history, minYStep: minYStep,
            valuePrecision: valuePrecision, onBack: onBack, onAdd: onAdd, addLabel: addLabel,
            targetValue: targetValue, targetLabel: targetLabel, missingDays: missingDays, chartType: chartType,
            signedBars: signedBars, negativeColor: negativeColor, customChart: customChart,
            defaultRange: defaultRange, availableRanges: availableRanges, showSummary: showSummary,
            onRangeChange: onRangeChange, summaryLabels: summaryLabels, bleedTop: bleedTop,
            content: { EmptyView() })
    }
}

/// `.glass-panel.glass-panel-flush-top` (iOS): 16% black, bottom-only 24pt corners, no top rim.
private struct FlushTopGlassPanel: View {
    var body: some View {
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: 0, bottomLeadingRadius: 24, bottomTrailingRadius: 24, topTrailingRadius: 0,
            style: .continuous)
        ZStack {
            shape.fill(Color.black.opacity(0.16))
            shape.strokeBorder(
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .white.opacity(0.14), location: 0.06),
                        .init(color: .white.opacity(0.14), location: 0.94),
                        .init(color: .white.opacity(0.08), location: 1),
                    ],
                    startPoint: .top, endPoint: .bottom),
                lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.52), radius: 16, x: 0, y: 12)
    }
}
