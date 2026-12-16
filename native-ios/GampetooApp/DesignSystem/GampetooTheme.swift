import SwiftUI
import UIKit
import CoreText
import GampetooCore

// MARK: - Brand Color Palette (exact match to src/index.css @theme)

public enum GampetooColors {
    public static let forest950 = Color(red: 0x13 / 255.0, green: 0x2F / 255.0, blue: 0x18 / 255.0)
    public static let forest900 = Color(red: 0x1D / 255.0, green: 0x47 / 255.0, blue: 0x24 / 255.0)
    public static let forest800 = Color(red: 0x23 / 255.0, green: 0x57 / 255.0, blue: 0x2C / 255.0)
    public static let forest700 = Color(red: 0x29 / 255.0, green: 0x65 / 255.0, blue: 0x33 / 255.0)
    public static let forest600 = Color(red: 0x32 / 255.0, green: 0x7B / 255.0, blue: 0x3E / 255.0)
    public static let forest500 = Color(red: 0x3B / 255.0, green: 0x91 / 255.0, blue: 0x49 / 255.0)

    public static let avocadoYellow = Color(red: 0xFA / 255.0, green: 0xEA / 255.0, blue: 0x5C / 255.0)
    public static let avocadoLime = Color(red: 0x9D / 255.0, green: 0xC7 / 255.0, blue: 0x30 / 255.0)

    public static let glassDockTint = Color(red: 8 / 255.0, green: 20 / 255.0, blue: 11 / 255.0).opacity(0.56)
    public static let glassOrbTint = Color(red: 10 / 255.0, green: 26 / 255.0, blue: 14 / 255.0).opacity(0.58)
    public static let glassPopoverTint = Color(red: 10 / 255.0, green: 24 / 255.0, blue: 13 / 255.0).opacity(0.76)

    public static let proteinUnder = Color(red: 248 / 255.0, green: 113 / 255.0, blue: 113 / 255.0)
    public static let proteinNear = Color(red: 252 / 255.0, green: 211 / 255.0, blue: 77 / 255.0)
    public static let proteinReached = Color(red: 74 / 255.0, green: 222 / 255.0, blue: 128 / 255.0)
    public static let proteinOver = Color(red: 192 / 255.0, green: 132 / 255.0, blue: 252 / 255.0)
}

// MARK: - Typography Helper (Vazirmatn if bundled, graceful SF Arabic fallback)

public enum GampetooFont {
    private static let registered: Bool = {
        for name in ["Vazirmatn-Regular", "Vazirmatn-Medium", "Vazirmatn-Bold"] {
            let url = Bundle.main.url(forResource: name, withExtension: "ttf", subdirectory: "Fonts")
                ?? Bundle.main.url(forResource: name, withExtension: "ttf")
            if let url { CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil) }
        }
        return true
    }()

    /// Call once at launch so the first frame already renders Vazirmatn.
    public static func registerBundledFonts() { _ = registered }

    /// The web only loads Vazirmatn 400/500/700, so CSS maps semibold (600) to 700.
    public static func font(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        _ = registered
        let name: String
        switch weight {
        case .bold, .heavy, .black, .semibold: name = "Vazirmatn-Bold"
        case .medium: name = "Vazirmatn-Medium"
        default: name = "Vazirmatn-Regular"
        }
        return .custom(name, size: size)
    }
}

// MARK: - Haptics

public enum GampetooHaptics {
    public static func light() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    public static func medium() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    public static func selection() {
        UISelectionFeedbackGenerator().selectionChanged()
    }

    public static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}

// MARK: - Bundle Image Loader (supports BG.webp and character icons/*.webp)

public struct BundleAssetImage: View {
    public let name: String
    public let ext: String

    public init(_ name: String, ext: String = "webp") {
        self.name = name
        self.ext = ext
    }

    public var body: some View {
        if let uiImage = Self.loadUIImage(name: name, ext: ext) {
            Image(uiImage: uiImage)
                .resizable()
        } else {
            Color.clear
        }
    }

    public static func loadUIImage(name: String, ext: String) -> UIImage? {
        if let url = Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "Images"),
           let data = try? Data(contentsOf: url),
           let img = UIImage(data: data) {
            return img
        }
        if let url = Bundle.main.url(forResource: name, withExtension: ext),
           let data = try? Data(contentsOf: url),
           let img = UIImage(data: data) {
            return img
        }
        return UIImage(named: name)
    }
}

public enum CharacterIcons {
    private static let workoutIconNames: [String: String] = [
        "push": "push",
        "pull": "pull",
        "legs": "legs",
        "upper": "upper",
        "lower": "lower",
        "full_body": "full-body",
    ]

    public static func workoutIconName(workoutType: String?, gender: Gender?) -> String? {
        guard let workoutType, let base = workoutIconNames[workoutType] else { return nil }
        let suffix = gender == .female ? "female" : "male"
        return "\(base)-\(suffix)"
    }

    public static func walkIconName(gender: Gender?) -> String {
        "walk-\(gender == .female ? "female" : "male")"
    }

    public static func avatarIconName(gender: Gender?) -> String {
        guard let gender else { return "avatar-default" }
        return "avatar-\(gender == .female ? "female" : "male")"
    }
}

// MARK: - Mesh Background (exact match to MeshGradientBackground.tsx)

public struct GampetooMeshBackground: View {
    public init() {}

    public var body: some View {
        GeometryReader { geo in
            ZStack {
                GampetooColors.forest800
                BundleAssetImage("BG", ext: "webp")
                    .scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

// MARK: - iOS Dark Liquid Glass View Modifiers (exact match to src/index.css)

// MARK: - Glass recipes — exact ports of `[data-platform="ios"]` rules in src/index.css.

/// An inset hairline along the top edge (CSS `inset 0 0.75px 0 0 rgb(255 255 255 / a)`).
private struct TopSpecular: View {
    let radius: CGFloat
    let alpha: Double
    let width: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .strokeBorder(
                LinearGradient(
                    stops: [
                        .init(color: Color.white.opacity(alpha), location: 0),
                        .init(color: Color.white.opacity(alpha * 0.0), location: 0.28),
                    ],
                    startPoint: .top, endPoint: .bottom
                ),
                lineWidth: width
            )
    }
}

/// `.glass-panel` (iOS): 16% black, 0.5pt rim white 14%, top specular 24%, `0 12px 32px -14px` shadow.
public struct GampetooGlassPanelModifier: ViewModifier {
    let cornerRadius: CGFloat

    public func body(content: Content) -> some View {
        content
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(Color.black.opacity(0.16))
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5)
                    TopSpecular(radius: cornerRadius, alpha: 0.24, width: 0.75)
                }
                .shadow(color: Color.black.opacity(0.52), radius: 16, x: 0, y: 8)
            )
    }
}

/// `.glass-chip` (iOS): 18% black, rim white 12%, top specular 18%; optional status ring (protein tile).
public struct GampetooGlassChipModifier: ViewModifier {
    let cornerRadius: CGFloat
    let ringColor: Color?

    public func body(content: Content) -> some View {
        content
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(Color.black.opacity(0.18))
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5)
                    TopSpecular(radius: cornerRadius, alpha: 0.18, width: 0.5)
                    if let ringColor {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(ringColor.opacity(0.70), lineWidth: 2)
                    }
                }
            )
    }
}

/// `.glass-action` (iOS): white 11%, rim white 22%, top specular 36%.
public struct GampetooGlassActionModifier: ViewModifier {
    let cornerRadius: CGFloat

    public func body(content: Content) -> some View {
        content
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(Color.white.opacity(0.11))
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.5)
                    TopSpecular(radius: cornerRadius, alpha: 0.36, width: 0.75)
                }
                .shadow(color: Color.black.opacity(0.58), radius: 12, x: 0, y: 6)
            )
    }
}

/// `.selector-pill` (iOS): 22% black, rim white 14%.
public struct GampetooSelectorPillModifier: ViewModifier {
    let cornerRadius: CGFloat
    public func body(content: Content) -> some View {
        content.background(
            ZStack {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).fill(Color.black.opacity(0.22))
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5)
                TopSpecular(radius: cornerRadius, alpha: 0.20, width: 0.5)
            }
        )
    }
}

/// `.ios-inset-group`: 26% black, rim white 11%.
public struct GampetooInsetGroupModifier: ViewModifier {
    let cornerRadius: CGFloat
    public func body(content: Content) -> some View {
        content.background(
            ZStack {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).fill(Color.black.opacity(0.26))
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).strokeBorder(Color.white.opacity(0.11), lineWidth: 0.5)
            }
        )
    }
}

/// Refractive navigation-layer glass: `.ios-glass-dock/orb/popover/sidebar` (blur + tint + specular rim).
public struct GampetooNavGlassModifier: ViewModifier {
    public enum Kind { case dock, orb, popover, sidebar }
    let kind: Kind
    let shape: AnyShape

    private var tint: Color {
        switch kind {
        case .dock: return Color(red: 8/255, green: 20/255, blue: 11/255).opacity(0.56)
        case .orb: return Color(red: 10/255, green: 26/255, blue: 14/255).opacity(0.58)
        case .popover: return Color(red: 10/255, green: 24/255, blue: 13/255).opacity(0.76)
        case .sidebar: return Color(red: 9/255, green: 22/255, blue: 12/255).opacity(0.72)
        }
    }
    private var specular: Double { kind == .orb ? 0.32 : 0.26 }
    private var rim: Double { kind == .sidebar ? 0.20 : (kind == .orb ? 0.22 : 0.18) }
    private var shadowAlpha: Double { kind == .popover ? 0.74 : (kind == .sidebar ? 0.65 : 0.64) }
    private var shadowRadius: CGFloat { kind == .popover ? 28 : 17 }

    public func body(content: Content) -> some View {
        content.background(
            ZStack {
                shape.fill(.ultraThinMaterial)
                shape.fill(tint)
                shape.stroke(Color.white.opacity(rim), lineWidth: 0.5)
                shape.stroke(
                    LinearGradient(
                        stops: [.init(color: .white.opacity(specular), location: 0),
                                .init(color: .white.opacity(0), location: 0.3)],
                        startPoint: .top, endPoint: .bottom),
                    lineWidth: 1)
            }
            .shadow(color: .black.opacity(shadowAlpha), radius: shadowRadius, x: 0, y: kind == .popover ? 14 : 8)
        )
    }
}

/// `.glass-tap` / `:active` — scale(0.965) with the web's springy easing.
public struct GampetooPressScaleStyle: ButtonStyle {
    public var scale: CGFloat
    public init(scale: CGFloat = 0.965) { self.scale = scale }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(.spring(response: 0.26, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

public extension View {
    func gampetooGlassPanel(cornerRadius: CGFloat = 28) -> some View {
        modifier(GampetooGlassPanelModifier(cornerRadius: cornerRadius))
    }

    func gampetooGlassChip(cornerRadius: CGFloat = 18, ringColor: Color? = nil) -> some View {
        modifier(GampetooGlassChipModifier(cornerRadius: cornerRadius, ringColor: ringColor))
    }

    func gampetooGlassAction(cornerRadius: CGFloat = 20) -> some View {
        modifier(GampetooGlassActionModifier(cornerRadius: cornerRadius))
    }

    func gampetooSelectorPill(cornerRadius: CGFloat = 16) -> some View {
        modifier(GampetooSelectorPillModifier(cornerRadius: cornerRadius))
    }

    func gampetooInsetGroup(cornerRadius: CGFloat = 20) -> some View {
        modifier(GampetooInsetGroupModifier(cornerRadius: cornerRadius))
    }

    func gampetooNavGlass(_ kind: GampetooNavGlassModifier.Kind, shape: some Shape) -> some View {
        modifier(GampetooNavGlassModifier(kind: kind, shape: AnyShape(shape)))
    }
}
