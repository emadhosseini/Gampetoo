import SwiftUI
import GampetooCore

public enum SideMenuDestination: String, Identifiable {
    case workoutLibrary
    case programBuilder
    case nutritionEditor
    case settings

    public var id: String { rawValue }
}

/// Exact native SwiftUI port of `src/components/SideMenu.tsx`:
/// - Right-edge interactive swipe gesture (`32pt` strip on the right edge) to drag open at 120fps
/// - Dark refractive Liquid Glass sidebar (`min(80% width, 320pt)`)
/// - Smoothly blurs the page content behind it as it opens
/// - Exact menu hierarchy: Profile, برنامه تمرینی (کتابخانه تمرین‌ها + تقویم تمرینی), برنامه غذایی, تنظیمات
public struct RightEdgeSideMenuContainer<Content: View>: View {
    @Environment(GampetooStore.self) private var store

    @Binding public var isOpen: Bool
    public let onSelectDestination: (SideMenuDestination) -> Void
    @ViewBuilder public let content: () -> Content

    @State private var dragTranslation: CGFloat = 0
    @State private var isDragging = false
    @State private var trainingExpanded = true

    private var username: String { store.currentUsername ?? "" }

    private var displayName: String {
        _ = store.revision
        return store.kvStore.get(SyncKeys.scoped(SyncKeys.userName, username: username)) ?? username
    }

    private var userGender: Gender? {
        _ = store.revision
        guard let raw = store.kvStore.get(SyncKeys.scoped(SyncKeys.userGender, username: username)) else { return nil }
        return Gender(rawValue: raw)
    }

    public var body: some View {
        GeometryReader { geo in
            let drawerWidth = min(geo.size.width * 0.80, 320)
            let baseOpenPx: CGFloat = isOpen ? drawerWidth : 0
            // Note: In RTL, dragging from right-to-left has NEGATIVE x translation (physical screen coords)
            // or POSITIVE in flipped coordinate space. Using global screen space via `.coordinateSpace`:
            // In RTL SwiftUI DragGesture, leading->trailing drag has positive `width` (moving leftward!).
            let currentOpenPx = min(drawerWidth, max(0, baseOpenPx + (isDragging ? dragTranslation : 0)))
            let progress = drawerWidth > 0 ? currentOpenPx / drawerWidth : 0

            ZStack(alignment: .leading) { // `.leading` == RIGHT edge in RTL!
                content()
                    .frame(width: geo.size.width, height: geo.size.height)
                    .blur(radius: progress * 6)
                    .allowsHitTesting(!isOpen)

                // Invisible right-edge swipe strip when closed (32pt along right edge)
                if !isOpen {
                    Color.clear
                        .frame(width: 32, height: geo.size.height)
                        .contentShape(Rectangle())
                        .highPriorityGesture(
                            DragGesture(minimumDistance: 8, coordinateSpace: .global)
                                .onChanged { value in
                                    // Global space is physical LTR: pulling leftward from right edge gives negative width.
                                    guard abs(value.translation.width) > abs(value.translation.height) * 0.8 else { return }
                                    isDragging = true
                                    dragTranslation = max(0, -value.translation.width)
                                }
                                .onEnded { value in
                                    let pulled = -value.translation.width
                                    let predicted = -value.predictedEndTranslation.width
                                    let shouldOpen = pulled > drawerWidth * 0.28 || predicted > drawerWidth * 0.45
                                    if shouldOpen { GampetooHaptics.light() }
                                    withAnimation(.spring(response: 0.32, dampingFraction: 0.84)) {
                                        isOpen = shouldOpen
                                        isDragging = false
                                        dragTranslation = 0
                                    }
                                }
                        )
                }

                // Dimmed tap-to-close backdrop
                if progress > 0.01 {
                    Color.black.opacity(0.28 * progress)
                        .ignoresSafeArea()
                        .onTapGesture {
                            closeDrawer()
                        }
                }

                // Sliding Liquid Glass Sidebar Panel (anchored to right edge = `.leading` in RTL)
                if progress > 0.005 || isOpen {
                    sidebarPanel(width: drawerWidth)
                        .offset(x: -(drawerWidth - currentOpenPx))
                        .gesture(
                            DragGesture(minimumDistance: 10, coordinateSpace: .global)
                                .onChanged { value in
                                    guard abs(value.translation.width) > abs(value.translation.height) else { return }
                                    isDragging = true
                                    // Dragging back rightward to close gives positive width in global space.
                                    dragTranslation = min(0, -value.translation.width)
                                }
                                .onEnded { value in
                                    let pushedRight = value.translation.width
                                    let predictedRight = value.predictedEndTranslation.width
                                    let shouldClose = pushedRight > 60 || predictedRight > drawerWidth * 0.40
                                    withAnimation(.spring(response: 0.30, dampingFraction: 0.85)) {
                                        if shouldClose { isOpen = false }
                                        isDragging = false
                                        dragTranslation = 0
                                    }
                                }
                        )
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    private func closeDrawer() {
        withAnimation(.spring(response: 0.30, dampingFraction: 0.85)) {
            isOpen = false
            isDragging = false
            dragTranslation = 0
        }
    }

    private func openDestination(_ dest: SideMenuDestination) {
        GampetooHaptics.light()
        closeDrawer()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
            onSelectDestination(dest)
        }
    }

    private func sidebarPanel(width: CGFloat) -> some View {
        VStack(spacing: 0) {
            // Profile Header
            HStack(spacing: 12) {
                BundleAssetImage(CharacterIcons.avatarIconName(gender: userGender), ext: "webp")
                    .scaledToFit()
                    .frame(width: 52, height: 52)
                    .clipShape(Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 1))

                VStack(alignment: .leading, spacing: 3) {
                    Text(displayName.isEmpty ? "کاربر گمپتو" : displayName)
                        .font(GampetooFont.font(size: 16.5, weight: .bold))
                        .foregroundStyle(.white)
                    Text("@\(username)")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.60))
                }
                Spacer()
            }
            .padding(.horizontal, 18)
            .padding(.top, 20)
            .padding(.bottom, 18)

            Divider().background(Color.white.opacity(0.12))

            ScrollView {
                VStack(spacing: 10) {
                    // Collapsible "برنامه تمرینی" section matching SideMenu.tsx
                    VStack(spacing: 6) {
                        Button {
                            GampetooHaptics.selection()
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                                trainingExpanded.toggle()
                            }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "dumbbell.fill")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(GampetooColors.avocadoYellow)
                                    .frame(width: 24)
                                Text("برنامه تمرینی")
                                    .font(GampetooFont.font(size: 15, weight: .bold))
                                    .foregroundStyle(.white)
                                Spacer()
                                Image(systemName: trainingExpanded ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Color.white.opacity(0.65))
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 13)
                            .gampetooGlassChip(cornerRadius: 16)
                        }
                        .buttonStyle(.plain)

                        if trainingExpanded {
                            VStack(spacing: 6) {
                                menuRow(title: "کتابخانه تمرین‌ها", icon: "books.vertical.fill") {
                                    openDestination(.workoutLibrary)
                                }
                                menuRow(title: "تقویم تمرینی", icon: "calendar") {
                                    openDestination(.programBuilder)
                                }
                            }
                            .padding(.leading, 14)
                        }
                    }

                    menuRow(title: "برنامه غذایی", icon: "fork.knife") {
                        openDestination(.nutritionEditor)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 14)
            }

            Spacer()

            Divider().background(Color.white.opacity(0.12))

            // Pinned Settings Button at bottom (exact match to SideMenu.tsx)
            Button {
                openDestination(.settings)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(GampetooColors.avocadoYellow)
                    Text("تنظیمات")
                        .font(GampetooFont.font(size: 15.5, weight: .bold))
                        .foregroundStyle(.white)
                    Spacer()
                    Image(systemName: "chevron.left")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.55))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .gampetooGlassAction(cornerRadius: 18)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 14)
            .padding(.vertical, 14)
        }
        .frame(width: width)
        .frame(maxHeight: .infinity)
        .background(
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay(Color(red: 9 / 255.0, green: 22 / 255.0, blue: 12 / 255.0).opacity(0.76))
                .overlay(alignment: .trailing) {
                    Rectangle()
                        .fill(Color.white.opacity(0.20))
                        .frame(width: 0.75)
                }
                .ignoresSafeArea()
        )
        .shadow(color: Color.black.opacity(0.65), radius: 28, x: -8, y: 0)
    }

    private func menuRow(title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.88))
                    .frame(width: 24)
                Text(title)
                    .font(GampetooFont.font(size: 14.5, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                Image(systemName: "chevron.left")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.45))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .gampetooGlassChip(cornerRadius: 16)
        }
        .buttonStyle(.plain)
    }
}
