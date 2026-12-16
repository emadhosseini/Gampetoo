import SwiftUI
import GampetooCore

/// Port of `FreeMealCard.tsx`: amber card (`border-amber-700/40 bg-amber-500/10 rounded-2xl p-5`, centred).
/// Shows "N از M وعده آزاد این هفته باقی مونده" and a "وعده آزادم رو امروز خوردم" button that asks for
/// confirmation (web `window.confirm` -> alert) and marks one free meal used. Exhausted on a return visit:
/// only "وعده‌های آزاد این هفته تمام شده".
public struct PlanFreeMealCard: View {
    @Environment(GampetooStore.self) private var store
    @State private var justUsed = false
    @State private var confirming = false

    public init() {}

    private func usedTodayMessage(_ weekly: Int) -> String {
        weekly > 1 ? "امروز یکی از وعده‌های آزاد هفته رو خوردی" : "وعده آزاد هفته رو امروز خوردی"
    }

    public var body: some View {
        let status = store.freeMealStatus()
        let exhausted = status.remaining == 0

        return Group {
            if exhausted && !justUsed {
                card {
                    Text("وعده‌های آزاد این هفته تمام شده")
                        .font(GampetooFont.font(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                }
            } else {
                card {
                    VStack(spacing: 0) {
                        Text("🍕 وعده آزاد")
                            .font(GampetooFont.font(size: 20, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.bottom, 12)
                        Text(justUsed
                             ? usedTodayMessage(status.weeklyCount)
                             : "\(QuickAddSupport.faNumber(Double(status.remaining))) از \(QuickAddSupport.faNumber(Double(status.weeklyCount))) وعده آزاد این هفته باقی مونده")
                            .font(GampetooFont.font(size: 16, weight: .regular))
                            .foregroundStyle(.white)
                        if exhausted {
                            Text("وعده‌های آزاد این هفته تمام شده")
                                .font(GampetooFont.font(size: 14, weight: .regular))
                                .foregroundStyle(.white)
                                .padding(.top, 8)
                        } else {
                            Button { confirming = true } label: {
                                Text("وعده آزادم رو امروز خوردم")
                                    .font(GampetooFont.font(size: 14, weight: .bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 20)
                                    .padding(.vertical, 8)
                                    .gampetooGlassAction(cornerRadius: 12)
                            }
                            .buttonStyle(GampetooPressScaleStyle())
                            .padding(.top, 16)
                        }
                    }
                }
            }
        }
        .alert(
            status.remaining <= 1 ? "در صورت تایید، وعده‌های آزاد این هفته‌ات تموم می‌شه" : "ثبت بشه که وعده آزادت رو امروز خوردی؟",
            isPresented: $confirming
        ) {
            Button("انصراف", role: .cancel) {}
            Button("تایید") {
                store.markFreeMealUsed()
                justUsed = true
            }
        }
    }

    private func card<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        content()
            .multilineTextAlignment(.center)
            .padding(20)
            .frame(maxWidth: .infinity)
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.ultraThinMaterial)
                    RoundedRectangle(cornerRadius: 16, style: .continuous).fill(PlanColors.amber500.opacity(0.10))
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(PlanColors.amber700.opacity(0.40), lineWidth: 1)
                }
            )
    }
}
