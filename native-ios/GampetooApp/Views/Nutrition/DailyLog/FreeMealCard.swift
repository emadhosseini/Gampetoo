import SwiftUI
import GampetooCore

/// Port of `FreeMealCard.tsx`: the weekly free-meal allowance (amber card, `rounded-2xl p-5 text-center`).
///
/// The web's `window.confirm` is a native alert here. Uses `FreeMealEngine` (PlanTabSupport.swift) for state;
/// marking a meal as used calls `store.notifyMutation(baseKey: SyncKeys.freeMeal)`.
public struct FreeMealCard: View {
    @Environment(GampetooStore.self) private var store
    @State private var justUsed = false
    @State private var confirming = false

    public init() {}

    private func usedTodayMessage(_ weeklyCount: Int) -> String {
        weeklyCount > 1 ? "امروز یکی از وعده‌های آزاد هفته رو خوردی" : "وعده آزاد هفته رو امروز خوردی"
    }

    public var body: some View {
        _ = store.revision
        let username = store.currentUsername ?? ""
        let status = FreeMealEngine(store: store.kvStore).status(username: username)
        let exhausted = status.remaining == 0

        return Group {
            // A return visit after the allowance was already used up: just the plain status.
            if exhausted && !justUsed {
                card {
                    Text("وعده‌های آزاد این هفته تمام شده")
                        .font(GampetooFont.font(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                }
            } else {
                card {
                    Text("🍕 وعده آزاد")
                        .font(GampetooFont.font(size: 20, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.bottom, 12)

                    Text(justUsed
                         ? usedTodayMessage(status.weeklyCount)
                         : "\(DateUtility.toPersianDigits(String(status.remaining))) از \(DateUtility.toPersianDigits(String(status.weeklyCount))) وعده آزاد این هفته باقی مونده")
                        .font(GampetooFont.font(size: 16, weight: .regular))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)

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
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(GampetooPressScaleStyle())
                        .padding(.top, 16)
                    }
                }
            }
        }
        .alert(
            status.remaining <= 1
                ? "در صورت تایید، وعده‌های آزاد این هفته‌ات تموم می‌شه"
                : "ثبت بشه که وعده آزادت رو امروز خوردی؟",
            isPresented: $confirming
        ) {
            Button("تایید") {
                FreeMealEngine(store: store.kvStore).markUsed(username: username)
                store.notifyMutation(baseKey: SyncKeys.freeMeal)
                justUsed = true
            }
            Button("لغو", role: .cancel) {}
        }
    }

    @ViewBuilder
    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        VStack(spacing: 0) { content() }
            .frame(maxWidth: .infinity)
            .padding(20)
            .background(
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    // bg-amber-500/10 + border border-amber-700/40
                    shape.fill(Color(red: 245 / 255, green: 158 / 255, blue: 11 / 255).opacity(0.10))
                    shape.strokeBorder(Color(red: 180 / 255, green: 83 / 255, blue: 9 / 255).opacity(0.40), lineWidth: 1)
                }
            )
    }
}
