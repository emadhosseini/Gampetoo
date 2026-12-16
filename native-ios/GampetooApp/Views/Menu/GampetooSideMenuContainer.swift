import SwiftUI
import GampetooCore

/// Where a side-menu row sends the user (the web's `navigate(path)` targets).
public enum SideMenuRoute: String, Hashable, Sendable {
    /// `/settings/workouts` — کتابخانه تمرین‌ها
    case workoutLibrary
    /// `/settings/program` — تقویم تمرینی
    case programBuilder
    /// `/settings/nutrition` — برنامه غذایی
    case nutritionPlans
    /// `/profile` — header profile card
    case profile
}

/// Port of `src/components/SideMenu.tsx` (native-iOS branch).
///
/// Wraps `content` (the page) and overlays a right-edge drawer:
/// - Drawer width `min(0.8 * container, 320)`; physical right edge; `rounded-l-[34px]`.
/// - 24pt invisible edge strip (only while closed) starts an open swipe; 8pt drag threshold.
/// - Release snaps open when progress >= 0.4, else closed. Dragging an already fully open
///   drawer left by > 60pt closes it (the web's literal `CLOSE_DRAG_DISTANCE` rule). There is no
///   velocity/flick logic in the web — only distance — so none is added here.
/// - Snap spring: stiffness 360, damping 34, mass 0.9. Reduced motion: instant, no blur/scale.
/// - Page behind: blur 0->7, scale 1->0.95, corner radius 0->28 (follows drawer progress);
///   scrim `black 30%` while open, tap closes.
/// - Optional hamburger orb (44pt `.ios-glass-orb`) top-right while closed (`showsMenuButton`, the
///   web shows it on the home page only).
///
/// The caller may also drive `isOpen` externally; changes animate with the same spring.
public struct GampetooSideMenuContainer<Content: View>: View {
    @Environment(GampetooStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Binding private var isOpen: Bool
    private let onNavigate: (SideMenuRoute) -> Void
    private let onOpenSettings: () -> Void
    private let showsMenuButton: Bool
    private let currentRoute: SideMenuRoute?
    private let content: Content

    @State private var openPx: CGFloat = 0
    @State private var dragStartOpenPx: CGFloat?
    @State private var trainingOpen = false

    private static var drawerFraction: CGFloat { 0.8 }
    private static var maxDrawerWidth: CGFloat { 320 }
    private static var edgeTriggerWidth: CGFloat { 24 }
    private static var openThreshold: CGFloat { 0.4 }
    private static var closeDragDistance: CGFloat { 60 }
    private static var dragStartThreshold: CGFloat { 8 }

    /// - Parameters:
    ///   - showsMenuButton: show the top-right hamburger orb while closed (web: home page only).
    ///   - currentRoute: highlights the matching row (web: `pathname.startsWith(to)`).
    public init(
        isOpen: Binding<Bool>,
        onNavigate: @escaping (SideMenuRoute) -> Void,
        onOpenSettings: @escaping () -> Void,
        showsMenuButton: Bool = false,
        currentRoute: SideMenuRoute? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self._isOpen = isOpen
        self.onNavigate = onNavigate
        self.onOpenSettings = onOpenSettings
        self.showsMenuButton = showsMenuButton
        self.currentRoute = currentRoute
        self.content = content()
    }

    // MARK: Data

    private var username: String { store.currentUsername ?? "" }

    private var userName: String {
        _ = store.revision
        return store.kvStore.get(SyncKeys.scoped(SyncKeys.userName, username: username)) ?? username
    }

    private var userGender: Gender? {
        _ = store.revision
        guard let raw = store.kvStore.get(SyncKeys.scoped(SyncKeys.userGender, username: username)) else { return nil }
        return Gender(rawValue: raw)
    }

    private var appVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? ""
    }

    // MARK: Animation

    private var snapAnimation: Animation? {
        reduceMotion ? nil : .interpolatingSpring(mass: 0.9, stiffness: 360, damping: 34)
    }

    private func drawerWidth(_ container: CGFloat) -> CGFloat {
        min((container * Self.drawerFraction).rounded(), Self.maxDrawerWidth)
    }

    private func snapTo(_ next: Bool, width: CGFloat) {
        isOpen = next
        let target = next ? width : 0
        if let anim = snapAnimation {
            withAnimation(anim) { openPx = target }
        } else {
            openPx = target
        }
    }

    // MARK: Body

    public var body: some View {
        GeometryReader { geo in
            let width = drawerWidth(geo.size.width)
            let progress = width > 0 ? min(1, max(0, openPx / width)) : 0
            let effects = !reduceMotion && progress > 0

            ZStack(alignment: .trailing) {
                content
                    .environment(\.layoutDirection, .rightToLeft)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .blur(radius: effects ? progress * 7 : 0)
                    .scaleEffect(effects ? 1 - 0.05 * progress : 1)
                    .mask(
                        RoundedRectangle(cornerRadius: effects ? 28 * progress : 0, style: .continuous)
                            .ignoresSafeArea()
                    )

                // Scrim (z-40): black/30 when open, 200ms colour transition.
                Color.black.opacity(isOpen ? 0.30 : 0)
                    .ignoresSafeArea()
                    .allowsHitTesting(isOpen)
                    .onTapGesture { snapTo(false, width: width) }
                    .animation(.easeOut(duration: 0.2), value: isOpen)

                drawer(width: width, container: geo.size, insets: geo.safeAreaInsets, progress: progress)

                // Edge trigger (only while closed).
                if !isOpen {
                    Color.clear
                        .frame(width: Self.edgeTriggerWidth)
                        .frame(maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .highPriorityGesture(dragGesture(width: width))
                }

                if !isOpen && showsMenuButton {
                    menuButton(width: width)
                }
            }
            // Not clipped: full-bleed pages and modal backdrops extend into the safe areas.
            .frame(width: geo.size.width, height: geo.size.height)
            .onAppear { openPx = isOpen ? width : 0 }
            .onChange(of: width) { _, new in openPx = isOpen ? new : 0 }
            .onChange(of: isOpen) { _, new in
                let target = new ? width : 0
                guard abs(openPx - target) > 0.5, dragStartOpenPx == nil else { return }
                if let anim = snapAnimation {
                    withAnimation(anim) { openPx = target }
                } else {
                    openPx = target
                }
            }
        }
        // Physical coordinates inside: trailing == right edge, regardless of root RTL.
        .environment(\.layoutDirection, .leftToRight)
    }

    // MARK: Gestures

    /// Physical-space drag: dragging left (negative width) reveals more of the drawer.
    private func dragGesture(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: Self.dragStartThreshold, coordinateSpace: .global)
            .onChanged { value in
                guard width > 0 else { return }
                if dragStartOpenPx == nil {
                    // Horizontal intent only, so vertical scrolling inside the drawer still works.
                    guard abs(value.translation.width) >= abs(value.translation.height) else { return }
                    dragStartOpenPx = openPx
                }
                let start = dragStartOpenPx ?? openPx
                openPx = min(width, max(0, start - value.translation.width))
            }
            .onEnded { value in
                guard let start = dragStartOpenPx else { return }
                dragStartOpenPx = nil
                let deltaX = value.translation.width
                let startedFullyOpen = start >= width - 1
                let draggedLeftToClose = startedFullyOpen && deltaX < -Self.closeDragDistance
                let progress = width > 0 ? openPx / width : 0
                let next = !draggedLeftToClose && progress >= Self.openThreshold
                if next && !isOpen { GampetooHaptics.light() }
                snapTo(next, width: width)
            }
    }

    // MARK: Hamburger

    private func menuButton(width: CGFloat) -> some View {
        VStack {
            HStack {
                Spacer()
                Button {
                    GampetooHaptics.light()
                    snapTo(true, width: width)
                } label: {
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: 20, weight: .regular))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .modifier(OrbGlass())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("باز کردن منو")
            }
            // The container is already laid out inside the safe area.
            .padding(.top, 12)
            .padding(.trailing, 16)
            Spacer()
        }
    }

    // MARK: Drawer

    private func drawer(width: CGFloat, container: CGSize, insets: EdgeInsets, progress: CGFloat) -> some View {
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: 34, bottomLeadingRadius: 34,
            bottomTrailingRadius: 0, topTrailingRadius: 0, style: .continuous)

        return panelContent(width: width, container: container, insets: insets)
            .environment(\.layoutDirection, .rightToLeft)
            .frame(width: width)
            .frame(maxHeight: .infinity)
            .clipShape(shape)
            .background(
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(Color(red: 9 / 255, green: 22 / 255, blue: 12 / 255).opacity(0.72))
                    shape.strokeBorder(Color.white.opacity(0.20), lineWidth: 0.5)
                    shape.strokeBorder(
                        LinearGradient(
                            stops: [.init(color: .white.opacity(0.26), location: 0),
                                    .init(color: .white.opacity(0), location: 0.12)],
                            startPoint: .top, endPoint: .bottom),
                        lineWidth: 1)
                }
                .shadow(color: .black.opacity(0.65 * min(1, progress * 4)), radius: 24, x: -12, y: 0)
            )
            .ignoresSafeArea()
            .offset(x: width - openPx)
            .gesture(dragGesture(width: width))
            .accessibilityHidden(!isOpen)
    }

    private func panelContent(width: CGFloat, container: CGSize, insets: EdgeInsets) -> some View {
        let viewportHeight = container.height + insets.top + insets.bottom
        return ScrollView {
            VStack(spacing: 0) {
                VStack(spacing: 16) {
                    profileButton(width: width)
                    planningSection(width: width)
                }
                Spacer(minLength: 16)
                footer
            }
            .padding(.horizontal, 16)
            .padding(.top, insets.top + 12)
            .padding(.bottom, insets.bottom + 16)
            .padding(.leading, insets.trailing) // physical right inset (rtl leading)
            .frame(minHeight: viewportHeight)
        }
        .scrollIndicators(.hidden)
    }

    // MARK: Pieces

    private func go(_ route: SideMenuRoute, width: CGFloat) {
        GampetooHaptics.light()
        onNavigate(route)
        snapTo(false, width: width)
    }

    private func profileButton(width: CGFloat) -> some View {
        Button { go(.profile, width: width) } label: {
            HStack {
                HStack(spacing: 12) {
                    BundleAssetImage(CharacterIcons.avatarIconName(gender: userGender), ext: "webp")
                        .scaledToFit()
                        .frame(width: 48, height: 48)
                        .background(Circle().fill(Color.white.opacity(0.10)))
                        .clipShape(Circle())
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.20), lineWidth: 1))
                    VStack(alignment: .leading, spacing: 0) {
                        Text(userName)
                            .font(GampetooFont.font(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                        Text("مشاهده پروفایل")
                            .font(GampetooFont.font(size: 12))
                            .foregroundStyle(Color.white.opacity(0.55))
                    }
                }
                Spacer(minLength: 0)
                // lucide ChevronLeft -> physical left chevron.
                Image(systemName: "chevron.left")
                    .font(.system(size: 18, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.50))
            }
            .padding(16)
            .gampetooInsetGroup(cornerRadius: 24)
            .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(SideMenuPressStyle(scale: 0.98, stiffness: 460, damping: 24))
        .accessibilityLabel("رفتن به پروفایل")
    }

    private func planningSection(width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("برنامه‌ریزی")
                .font(GampetooFont.font(size: 11, weight: .bold))
                .foregroundStyle(Color.white.opacity(0.45))
                .padding(.horizontal, 12)

            VStack(spacing: 4) {
                VStack(spacing: 0) {
                    trainingToggle
                    if trainingOpen {
                        VStack(spacing: 4) {
                            trainingLink("کتابخانه تمرین‌ها", icon: "dumbbell", route: .workoutLibrary, width: width)
                            trainingLink("تقویم تمرینی", icon: "calendar", route: .programBuilder, width: width)
                        }
                        .padding(.top, 4)
                        .padding(.horizontal, 4)
                        .padding(.bottom, 4)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
                .clipped()

                nutritionLink(width: width)
            }
            .padding(6)
            .gampetooInsetGroup(cornerRadius: 26)
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
    }

    private var isTrainingRouteCurrent: Bool {
        currentRoute == .workoutLibrary || currentRoute == .programBuilder
    }

    private var trainingToggle: some View {
        Button {
            GampetooHaptics.light()
            withAnimation(reduceMotion ? nil : .interpolatingSpring(stiffness: 360, damping: 26)) {
                trainingOpen.toggle()
            }
        } label: {
            HStack(spacing: 12) {
                iconDisc(system: "dumbbell", tint: GampetooColors.avocadoLime, fill: GampetooColors.avocadoLime.opacity(0.20))
                Text("برنامه‌ریزی تمرینی")
                    .font(GampetooFont.font(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.down")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.50))
                    .rotationEffect(.degrees(trainingOpen ? 180 : 0))
                    .animation(.easeOut(duration: 0.2), value: trainingOpen)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(SideMenuRowStyle(shape: RoundedRectangle(cornerRadius: 20, style: .continuous),
                                      lens: trainingOpen, scale: 0.96, stiffness: 460, damping: 24))
        .accessibilityValue(trainingOpen ? "باز" : "بسته")
    }

    private func trainingLink(_ label: String, icon: String, route: SideMenuRoute, width: CGFloat) -> some View {
        let current = currentRoute == route
        return Button { go(route, width: width) } label: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .regular))
                    .foregroundStyle(current ? GampetooColors.avocadoYellow : Color.white.opacity(0.60))
                Text(label)
                    .font(GampetooFont.font(size: 12, weight: .semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.left")
                    .font(.system(size: 14, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.35))
            }
            .foregroundStyle(current ? GampetooColors.avocadoYellow : Color.white.opacity(0.90))
            // ps-9 (36, right in RTL) / pe-3.5 (14, left), py-2.5
            .padding(.leading, 36)
            .padding(.trailing, 14)
            .padding(.vertical, 10)
            .contentShape(Capsule())
        }
        .buttonStyle(SideMenuRowStyle(shape: Capsule(), lens: current, scale: 0.95, stiffness: 460, damping: 22))
    }

    private func nutritionLink(width: CGFloat) -> some View {
        let current = currentRoute == .nutritionPlans
        return Button { go(.nutritionPlans, width: width) } label: {
            HStack(spacing: 12) {
                iconDisc(system: "fork.knife", tint: GampetooColors.avocadoYellow,
                         fill: GampetooColors.avocadoYellow.opacity(0.18))
                Text("برنامه غذایی")
                    .font(GampetooFont.font(size: 14, weight: .bold))
                    .foregroundStyle(current ? GampetooColors.avocadoYellow : .white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.left")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.50))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(SideMenuRowStyle(shape: RoundedRectangle(cornerRadius: 20, style: .continuous),
                                      lens: current, scale: 0.96, stiffness: 460, damping: 24))
    }

    private func iconDisc(system: String, tint: Color, fill: Color) -> some View {
        Image(systemName: system)
            .font(.system(size: 16, weight: .regular))
            .foregroundStyle(tint)
            .frame(width: 32, height: 32)
            .background(Circle().fill(fill))
    }

    private var footer: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Color.white.opacity(0.10)).frame(height: 1)
            HStack {
                GampetooSettingsButton {
                    GampetooHaptics.light()
                    onOpenSettings()
                }
                Spacer(minLength: 0)
                Text("v\(appVersion)")
                    .environment(\.layoutDirection, .leftToRight)
                    .font(GampetooFont.font(size: 11, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.45))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.white.opacity(0.08)))
            }
            .padding(.top, 12)
        }
        .padding(.top, 16)
    }
}

// MARK: - Styles & glass helpers

/// framer-motion `whileTap` scale with a spring (stiffness/damping from the web) plus
/// the optional `ios-glass-lens` fill and `active:bg-white/8` pressed background.
private struct SideMenuRowStyle<S: InsettableShape>: ButtonStyle {
    let shape: S
    let lens: Bool
    let scale: CGFloat
    let stiffness: CGFloat
    let damping: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                if lens {
                    shape.fill(Color.white.opacity(0.07))
                        .overlay(shape.strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5))
                        .overlay(
                            shape.strokeBorder(
                                LinearGradient(
                                    stops: [.init(color: .white.opacity(0.24), location: 0),
                                            .init(color: .white.opacity(0), location: 0.25)],
                                    startPoint: .top, endPoint: .bottom),
                                lineWidth: 0.75))
                        .shadow(color: .black.opacity(0.26), radius: 4, x: 0, y: 2)
                } else if configuration.isPressed {
                    shape.fill(Color.white.opacity(0.08))
                }
            }
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(.interpolatingSpring(stiffness: stiffness, damping: damping), value: configuration.isPressed)
    }
}

private struct SideMenuPressStyle: ButtonStyle {
    let scale: CGFloat
    let stiffness: CGFloat
    let damping: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(.interpolatingSpring(stiffness: stiffness, damping: damping), value: configuration.isPressed)
    }
}

/// `.ios-glass-orb` (circle).
private struct OrbGlass: ViewModifier {
    func body(content: Content) -> some View {
        content.background(
            ZStack {
                Circle().fill(.ultraThinMaterial)
                Circle().fill(Color(red: 10 / 255, green: 26 / 255, blue: 14 / 255).opacity(0.58))
                Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.5)
                Circle().strokeBorder(
                    LinearGradient(
                        stops: [.init(color: .white.opacity(0.32), location: 0),
                                .init(color: .white.opacity(0), location: 0.3)],
                        startPoint: .top, endPoint: .bottom),
                    lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.64), radius: 15, x: 0, y: 14)
        )
    }
}
