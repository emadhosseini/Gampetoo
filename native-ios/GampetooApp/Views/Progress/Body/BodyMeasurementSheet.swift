import SwiftUI
import GampetooCore

/// Port of `BodyMeasurementModal.tsx` + `MeasurementPicker.tsx`: one modal for all eight metrics. Title = the metric
/// label, a dual wheel (whole cm . one decimal, LTR) over the metric's range, "ذخیره" / "بستن".
/// Present like `WeightLogSheet`: `.overlay { if open { BodyMeasurementSheet(type:, isPresented: $open, onSaved: { }) } }`.
public struct BodyMeasurementSheet: View {
    let type: MeasurementType
    @Binding var isPresented: Bool
    let onSaved: () -> Void

    public init(type: MeasurementType, isPresented: Binding<Bool>, onSaved: @escaping () -> Void) {
        self.type = type
        self._isPresented = isPresented
        self.onSaved = onSaved
    }

    public var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .gampetooModal(isPresented: $isPresented, title: type.labelFa) {
                BodyMeasurementSheetContent(type: type, isPresented: $isPresented, onSaved: onSaved)
            }
    }
}

private struct BodyMeasurementSheetContent: View {
    @Environment(GampetooStore.self) private var store
    let type: MeasurementType
    @Binding var isPresented: Bool
    let onSaved: () -> Void

    @State private var cm: Int = 40
    @State private var decimal: Int = 0
    @State private var loaded = false

    private var engine: BodyMeasurementsEngine { BodyMeasurementsEngine(store: store.kvStore) }

    var body: some View {
        VStack(spacing: 16) {
            if loaded {
                BodyMeasurementPicker(range: type.rangeCm, cm: $cm, decimal: $decimal)
            } else {
                Color.clear.frame(height: 120)
            }
            QAPrimaryButton(title: "ذخیره", action: save)
            QAGhostButton(title: "بستن") { isPresented = false }
        }
        .onAppear(perform: loadInitial)
    }

    private func loadInitial() {
        guard !loaded else { return }
        loaded = true
        let r = type.rangeCm
        let mid = ((Double(r.lowerBound) + Double(r.upperBound)) / 2).rounded()
        let latest = engine.getLatestValue(type, username: store.currentUsername ?? "") ?? mid
        let clamped = min(Double(r.upperBound), max(Double(r.lowerBound), latest))
        var c = Int(clamped.rounded(.down))
        var d = Int(((clamped - Double(c)) * 10).rounded())
        if d >= 10 { d = 0; c = min(r.upperBound, c + 1) }
        cm = c
        decimal = d
    }

    private func save() {
        guard let username = store.currentUsername else { isPresented = false; return }
        let value = (Double(cm) + Double(decimal) / 10 * 1)
        engine.logMeasurement(type, value: value, username: username)
        store.notifyMutation(baseKey: SyncKeys.bodyMeasurements)
        GampetooHaptics.success()
        onSaved()
        isPresented = false
    }
}

/// `MeasurementPicker.tsx`: whole cm wheel (w-16), ".", decimal wheel (w-14, Persian digits), laid out LTR.
struct BodyMeasurementPicker: View {
    let range: ClosedRange<Int>
    @Binding var cm: Int
    @Binding var decimal: Int

    var body: some View {
        HStack(spacing: 0) {
            GampetooWheelColumn(values: Array(range), selection: $cm, width: 64)
            Text(".")
                .font(GampetooFont.font(size: 24, weight: .bold))
                .foregroundStyle(.white)
                .padding(.bottom, 4)
            GampetooWheelColumn(values: Array(0...9), selection: $decimal, width: 56)
        }
        .environment(\.layoutDirection, .leftToRight)
        .frame(maxWidth: .infinity)
    }
}
