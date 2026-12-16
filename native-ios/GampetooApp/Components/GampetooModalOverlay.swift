import SwiftUI
import UIKit

/// Port of `src/components/ModalOverlay.tsx` (iOS platform styling: `.ios-modal-card > .glass-panel`).
///
/// - Backdrop: black 48% + blur(28) saturate(160%), fades in over 250ms.
/// - Card: `max-w-sm` (384pt), 24pt side margins, enters with opacity 220ms and
///   scale 0.93 / translateY 16 over 340ms (cubic-bezier .22,1,.36,1).
/// - Card surface: `rgb(10 24 13 / 78%)` + blur 36 + specular rim, radius 24 (`rounded-3xl`), padding 24.
/// - Keyboard: backdrop tap dismisses the keyboard first, then the modal on the next tap.
public struct GampetooModalOverlay<Content: View>: View {
    @Binding var isPresented: Bool
    let title: String?
    let content: () -> Content

    @State private var shown = false
    @State private var keyboardVisible = false

    public init(isPresented: Binding<Bool>, title: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self._isPresented = isPresented
        self.title = title
        self.content = content
    }

    private static var cardRadius: CGFloat { 24 }

    public var body: some View {
        GeometryReader { geo in
            ZStack {
                backdrop
                card(maxHeight: max(120, geo.size.height - 24))
                    .padding(.horizontal, 24)
                    .frame(maxWidth: 384 + 48)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .onAppear {
            withAnimation(.easeOut(duration: 0.25)) { shown = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            keyboardVisible = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardVisible = false
        }
    }

    private var backdrop: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial).opacity(shown ? 1 : 0)
            Color.black.opacity(shown ? 0.48 : 0)
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture {
            if keyboardVisible {
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            } else {
                isPresented = false
            }
        }
    }

    private func card(maxHeight: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: Self.cardRadius, style: .continuous)
        return ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 16) {
                if let title {
                    Text(title)
                        .font(GampetooFont.font(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                }
                content()
            }
            .multilineTextAlignment(.center)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: maxHeight)
        .fixedSize(horizontal: false, vertical: true)
        .background(
            ZStack {
                shape.fill(.ultraThinMaterial)
                shape.fill(Color(red: 10 / 255, green: 24 / 255, blue: 13 / 255).opacity(0.78))
                // inset 0 1px 0 white 26% (top specular) + inset 0 -0.5px white 8% (bottom)
                shape.strokeBorder(
                    LinearGradient(
                        stops: [
                            .init(color: .white.opacity(0.26), location: 0),
                            .init(color: .white.opacity(0.18), location: 0.12),
                            .init(color: .white.opacity(0.18), location: 0.9),
                            .init(color: .white.opacity(0.08), location: 1),
                        ],
                        startPoint: .top, endPoint: .bottom),
                    lineWidth: 0.75)
            }
            .shadow(color: .black.opacity(0.74), radius: 28, x: 0, y: 24)
        )
        .clipShape(shape)
        .opacity(shown ? 1 : 0)
        .scaleEffect(shown ? 1 : 0.93)
        .offset(y: shown ? 0 : 16)
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.34), value: shown)
    }
}

// MARK: - Hoisting (modals declared inside clipped / offset pager panels)

/// Modal declared somewhere inside a `.gampetooModalHost()` subtree; rendered by the host at the tab root so it
/// centres on the whole screen instead of the (clipped, offset, content-height) panel that declared it.
struct GampetooHoistedModal: Identifiable {
    let id: UUID
    let view: AnyView
}

struct GampetooHoistedModalKey: PreferenceKey {
    static var defaultValue: [GampetooHoistedModal] { [] }
    static func reduce(value: inout [GampetooHoistedModal], nextValue: () -> [GampetooHoistedModal]) {
        value.append(contentsOf: nextValue())
    }
}

private struct GampetooModalHoistingKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var gampetooModalHoisting: Bool {
        get { self[GampetooModalHoistingKey.self] }
        set { self[GampetooModalHoistingKey.self] = newValue }
    }
}

private struct GampetooModalHostModifier: ViewModifier {
    @Environment(\.gampetooModalHoisting) private var hasOuterHost

    func body(content: Content) -> some View {
        // Nested inside another host: stay transparent, the outermost host renders all modals.
        if hasOuterHost {
            content
        } else {
            host(content)
        }
    }

    private func host(_ content: Content) -> some View {
        content
            .environment(\.gampetooModalHoisting, true)
            .overlayPreferenceValue(GampetooHoistedModalKey.self) { entries in
                ZStack {
                    ForEach(entries) { entry in
                        entry.view
                            .transition(.opacity.animation(.easeOut(duration: 0.2)))
                            .zIndex(100)
                    }
                }
                .animation(.easeOut(duration: 0.2), value: entries.map(\.id))
            }
            // Consumed here: don't let an outer host render the same modals twice.
            .transformPreference(GampetooHoistedModalKey.self) { $0 = [] }
    }
}

private struct GampetooModalPresenter<M: View>: ViewModifier {
    @Environment(\.gampetooModalHoisting) private var hoisting
    @State private var id = UUID()
    let isPresented: Binding<Bool>
    let title: String?
    let modal: () -> M

    func body(content: Content) -> some View {
        if hoisting {
            content.preference(
                key: GampetooHoistedModalKey.self,
                value: isPresented.wrappedValue
                    ? [GampetooHoistedModal(
                        id: id,
                        view: AnyView(GampetooModalOverlay(isPresented: isPresented, title: title, content: modal)))]
                    : [])
        } else {
            ZStack {
                content
                if isPresented.wrappedValue {
                    GampetooModalOverlay(isPresented: isPresented, title: title, content: modal)
                        .transition(.opacity.animation(.easeOut(duration: 0.2)))
                        .zIndex(100)
                }
            }
        }
    }
}

public extension View {
    /// Tab-root host: modals declared by `.gampetooModal` anywhere inside (e.g. in clipped pager panels) are
    /// rendered here, full-size over this view, so they centre on the screen.
    func gampetooModalHost() -> some View { modifier(GampetooModalHostModifier()) }

    /// `.gampetooModal(isPresented:title:) { ... }` — overlay presentation matching ModalOverlay.tsx.
    /// Inside a `.gampetooModalHost()` subtree the card is hoisted to the host.
    func gampetooModal<M: View>(isPresented: Binding<Bool>, title: String? = nil, @ViewBuilder content: @escaping () -> M) -> some View {
        modifier(GampetooModalPresenter(isPresented: isPresented, title: title, modal: content))
    }
}
