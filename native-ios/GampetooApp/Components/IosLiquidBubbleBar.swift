import SwiftUI

public struct LiquidTabItem<ID: Hashable>: Identifiable {
    public let id: ID
    public let title: String
    public let systemImage: String

    public init(id: ID, title: String, systemImage: String) {
        self.id = id
        self.title = title
        self.systemImage = systemImage
    }
}

/// Faithful native SwiftUI port of `IosLiquidBubbleBar.tsx`:
/// - True dark Liquid Glass dock/pill with `.ultraThinMaterial` + forest glass tint + top specular rim
/// - Ultra-transparent crystal-glass sliding optical lens with spring physics
/// - Interactive 120fps finger scrubbing across tabs with haptic ticks on each tab boundary
public struct IosLiquidBubbleBar<ID: Hashable>: View {
    public let items: [LiquidTabItem<ID>]
    @Binding public var selection: ID
    public var height: CGFloat
    public var compactHorizontal: Bool

    @Namespace private var lensNamespace
    @State private var isDragging = false
    @State private var hoveredId: ID?

    public init(
        items: [LiquidTabItem<ID>],
        selection: Binding<ID>,
        height: CGFloat = 62,
        compactHorizontal: Bool = false
    ) {
        self.items = items
        self._selection = selection
        self.height = height
        self.compactHorizontal = compactHorizontal
    }

    private var effectiveSelectedId: ID {
        hoveredId ?? selection
    }

    public var body: some View {
        GeometryReader { geo in
            let count = max(items.count, 1)
            let slotWidth = geo.size.width / CGFloat(count)

            HStack(spacing: 0) {
                ForEach(items) { item in
                    let isActive = item.id == effectiveSelectedId
                    Button {
                        if selection != item.id {
                            GampetooHaptics.selection()
                            withAnimation(.spring(response: 0.30, dampingFraction: 0.78)) {
                                selection = item.id
                            }
                        }
                    } label: {
                        ZStack {
                            if isActive {
                                Capsule(style: .continuous)
                                    .fill(Color.white.opacity(isDragging ? 0.11 : 0.07))
                                    .overlay(
                                        Capsule(style: .continuous)
                                            .strokeBorder(
                                                LinearGradient(
                                                    colors: [
                                                        Color.white.opacity(isDragging ? 0.34 : 0.24),
                                                        Color.white.opacity(isDragging ? 0.14 : 0.08),
                                                    ],
                                                    startPoint: .top,
                                                    endPoint: .bottom
                                                ),
                                                lineWidth: 0.75
                                            )
                                    )
                                    .shadow(color: Color.black.opacity(0.26), radius: 5, x: 0, y: 2)
                                    .padding(4)
                                    .matchedGeometryEffect(id: "liquid-lens", in: lensNamespace)
                            }

                            if compactHorizontal {
                                HStack(spacing: 6) {
                                    Image(systemName: item.systemImage)
                                        .font(.system(size: 14, weight: isActive ? .semibold : .medium))
                                    Text(item.title)
                                        .font(GampetooFont.font(size: 13, weight: isActive ? .bold : .medium))
                                        .lineLimit(1)
                                }
                                .foregroundStyle(isActive ? GampetooColors.avocadoYellow : Color.white.opacity(0.80))
                            } else {
                                VStack(spacing: 3) {
                                    Image(systemName: item.systemImage)
                                        .font(.system(size: 19, weight: isActive ? .semibold : .regular))
                                    Text(item.title)
                                        .font(GampetooFont.font(size: 10.5, weight: isActive ? .bold : .medium))
                                        .lineLimit(1)
                                }
                                .foregroundStyle(isActive ? GampetooColors.avocadoYellow : Color.white.opacity(0.80))
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .gesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { value in
                        if !isDragging {
                            isDragging = true
                        }
                        // RTL visual layout: rightmost slot is index 0
                        let clampedX = min(max(0, value.location.x), geo.size.width - 1)
                        let visualIdx = Int(clampedX / slotWidth)
                        let rtlIdx = max(0, min(items.count - 1, (items.count - 1) - visualIdx))
                        let candidate = items[rtlIdx].id
                        if hoveredId != candidate {
                            GampetooHaptics.selection()
                            withAnimation(.spring(response: 0.24, dampingFraction: 0.80)) {
                                hoveredId = candidate
                            }
                        }
                    }
                    .onEnded { _ in
                        if let finalId = hoveredId, finalId != selection {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.80)) {
                                selection = finalId
                            }
                        }
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                            hoveredId = nil
                            isDragging = false
                        }
                    }
            )
        }
        .frame(height: height)
        .background(
            Capsule(style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    Capsule(style: .continuous)
                        .fill(GampetooColors.glassDockTint)
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.26),
                                    Color.white.opacity(0.14),
                                    Color.white.opacity(0.09),
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.75
                        )
                )
                .shadow(color: Color.black.opacity(0.60), radius: 22, x: 0, y: 12)
        )
    }
}

/// Detached circular Liquid Glass (+) orb matching iOS 26/27 floating dock pattern.
public struct IosLiquidGlassOrbButton: View {
    public let isOpen: Bool
    public let action: () -> Void

    public var body: some View {
        Button {
            GampetooHaptics.light()
            action()
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(isOpen ? GampetooColors.avocadoYellow : Color.white)
                .rotationEffect(.degrees(isOpen ? 45 : 0))
                .animation(.spring(response: 0.28, dampingFraction: 0.74), value: isOpen)
                .frame(width: 62, height: 62)
                .background(
                    Circle()
                        .fill(.ultraThinMaterial)
                        .overlay(Circle().fill(GampetooColors.glassOrbTint))
                        .overlay(
                            Circle()
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [Color.white.opacity(0.32), Color.white.opacity(0.12)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    ),
                                    lineWidth: 0.75
                                )
                        )
                        .shadow(color: Color.black.opacity(0.60), radius: 20, x: 0, y: 12)
                )
        }
        .buttonStyle(.plain)
    }
}

/// Floating Liquid Glass Quick-Add Popover springing upward from the (+) orb.
public struct IosQuickAddPopover: View {
    public struct QuickAction: Identifiable {
        public let id = UUID()
        public let title: String
        public let emoji: String
        public let action: () -> Void
    }

    public let actions: [QuickAction]

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
    ]

    public var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("ثبت سریع")
                    .font(GampetooFont.font(size: 12, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.65))
                Spacer()
                Capsule()
                    .fill(Color.white.opacity(0.22))
                    .frame(width: 32, height: 4)
            }
            .padding(.horizontal, 6)

            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(actions) { item in
                    Button {
                        GampetooHaptics.light()
                        item.action()
                    } label: {
                        VStack(spacing: 8) {
                            Text(item.emoji)
                                .font(.system(size: 24))
                                .frame(width: 44, height: 44)
                                .background(Circle().fill(Color.white.opacity(0.08)))
                            Text(item.title)
                                .font(GampetooFont.font(size: 13.5, weight: .medium))
                                .foregroundStyle(.white)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .gampetooGlassChip(cornerRadius: 20)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .fill(GampetooColors.glassPopoverTint)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.26), Color.white.opacity(0.10)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.75
                        )
                )
                .shadow(color: Color.black.opacity(0.70), radius: 28, x: 0, y: 16)
        )
    }
}
