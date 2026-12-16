import SwiftUI
import GampetooCore

private let wheelItemHeight: CGFloat = 40
private let wheelContainerHeight: CGFloat = wheelItemHeight * 3

private func faDigits(_ s: String) -> String {
    let fa: [Character] = ["۰", "۱", "۲", "۳", "۴", "۵", "۶", "۷", "۸", "۹"]
    return String(s.map { c in
        if let d = c.wholeNumberValue, c.isASCII { return fa[d] }
        return c
    })
}

/// Port of `WheelColumn.tsx`: 3 visible rows (40pt), snapping, centre row scaled 1.15 / neighbours 0.65 @ 45% opacity.
struct GampetooWheelColumn: View {
    let values: [Int]
    @Binding var selection: Int
    var format: (Int) -> String = { faDigits(String($0)) }
    var width: CGFloat

    @State private var scrolledID: Int?

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(spacing: 0) {
                ForEach(values, id: \.self) { value in
                    Text(format(value))
                        .font(GampetooFont.font(size: 24, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: wheelItemHeight)
                        .visualEffect { content, proxy in
                            let mid = proxy.frame(in: .named("wheel")).midY
                            let d = min(1, abs(mid - wheelContainerHeight / 2) / wheelItemHeight)
                            return content
                                .scaleEffect(1.15 - 0.5 * d)
                                .opacity(1 - 0.55 * d)
                        }
                        .id(value)
                }
            }
            .scrollTargetLayout()
        }
        .coordinateSpace(name: "wheel")
        .contentMargins(.vertical, wheelItemHeight, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $scrolledID, anchor: .center)
        .frame(width: width, height: wheelContainerHeight)
        .overlay {
            // Centre selection band — thin lines only.
            Rectangle()
                .fill(Color.clear)
                .frame(height: wheelItemHeight)
                .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.2)).frame(height: 1) }
                .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.2)).frame(height: 1) }
                .allowsHitTesting(false)
        }
        .onAppear { scrolledID = selection }
        .onChange(of: scrolledID) { _, new in
            guard let new, new != selection else { return }
            selection = new
            GampetooHaptics.selection()
        }
    }
}

/// Port of `WeightModal.tsx` + `WeightPicker.tsx` (kg wheel 0...250, "." , grams wheel 00...99, LTR).
/// Renders nothing (and takes no touches) while `isPresented` is false, so it can stay mounted in an `.overlay`.
public struct WeightLogSheet: View {
    @Binding var isPresented: Bool
    let onSaved: () -> Void

    public init(isPresented: Binding<Bool>, onSaved: @escaping () -> Void) {
        self._isPresented = isPresented
        self.onSaved = onSaved
    }

    public var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .gampetooModal(isPresented: $isPresented, title: "وزن") {
                WeightLogContent(isPresented: $isPresented, onSaved: onSaved)
            }
    }
}

/// Card content; created on each presentation so the wheels re-seed from the latest weight.
private struct WeightLogContent: View {
    @Environment(GampetooStore.self) private var store
    @Binding var isPresented: Bool
    let onSaved: () -> Void

    @State private var kg: Int = 70
    @State private var grams: Int = 0
    @State private var loaded = false

    private var engine: WeightEngine { WeightEngine(store: store.kvStore) }

    var body: some View {
        Group {
            if loaded {
                form
            } else {
                Color.clear.frame(height: wheelContainerHeight)
            }
        }
        .onAppear(perform: loadInitial)
    }

    private var form: some View {
            VStack(spacing: 16) {
                HStack(spacing: 0) {
                    GampetooWheelColumn(values: Array(0...250), selection: $kg, width: 64)
                    Text(".")
                        .font(GampetooFont.font(size: 24, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.bottom, 4)
                    GampetooWheelColumn(
                        values: Array(0...99), selection: $grams,
                        format: { faDigits(String(format: "%02d", $0)) }, width: 56)
                }
                .environment(\.layoutDirection, .leftToRight)
                .frame(maxWidth: .infinity)

                Button(action: save) {
                    Text("ذخیره")
                        .font(GampetooFont.font(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .gampetooGlassAction(cornerRadius: 16)
                }
                .buttonStyle(GampetooPressScaleStyle())

                Button { isPresented = false } label: {
                    Text("بستن")
                        .font(GampetooFont.font(size: 16, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(GampetooPressScaleStyle(scale: 0.98))
            }
    }

    private func loadInitial() {
        guard !loaded else { return }
        loaded = true
        let username = store.currentUsername ?? ""
        let latest = engine.getLatestWeight(username: username) ?? 70
        let clamped = min(250, max(0, latest))
        let k = Int(clamped.rounded(.down))
        var g = Int(((clamped - Double(k)) * 100).rounded())
        var kk = k
        if g >= 100 { g = 0; kk = min(250, k + 1) }
        kg = kk
        grams = g
    }

    private func save() {
        guard let username = store.currentUsername else { isPresented = false; return }
        let weight = (Double(kg) + Double(grams) / 100 * 1).rounded(toPlaces: 2)
        engine.logWeight(weight, username: username)
        store.notifyMutation(baseKey: SyncKeys.weightLog)
        GampetooHaptics.success()
        onSaved()
        isPresented = false
    }
}

private extension Double {
    func rounded(toPlaces p: Int) -> Double {
        let m = pow(10.0, Double(p))
        return (self * m).rounded() / m
    }
}
