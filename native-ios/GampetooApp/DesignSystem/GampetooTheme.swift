import SwiftUI
import UIKit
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
    public static func font(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        let name: String
        switch weight {
        case .bold, .heavy, .black:
            name = "Vazirmatn-Bold"
        case .semibold, .medium:
            name = "Vazirmatn-Medium"
        default:
            name = "Vazirmatn-Regular"
        }
        if UIFont(name: name, size: size) != nil {
            return .custom(name, size: size)
        }
        return .system(size: size, weight: weight, design: .rounded)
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

public struct GampetooGlassPanelModifier: ViewModifier {
    let cornerRadius: CGFloat

    public func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color.black.opacity(0.14))
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [
                                        Color(white: 219 / 255.0).opacity(0.35),
                                        Color(white: 219 / 255.0).opacity(0.22),
                                        Color(white: 219 / 255.0).opacity(0.12),
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 0.75
                            )
                    )
                    .shadow(color: Color.black.opacity(0.45), radius: 16, x: 0, y: 10)
            )
    }
}

public struct GampetooGlassChipModifier: ViewModifier {
    let cornerRadius: CGFloat
    let ringColor: Color?

    public func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color.black.opacity(0.10))
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(
                                ringColor?.opacity(0.82) ?? Color(white: 219 / 255.0).opacity(0.20),
                                lineWidth: ringColor != nil ? 1.5 : 0.5
                            )
                    )
                    .shadow(color: ringColor?.opacity(0.32) ?? .clear, radius: ringColor != nil ? 8 : 0)
            )
    }
}

public struct GampetooGlassActionModifier: ViewModifier {
    let cornerRadius: CGFloat

    public func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color.white.opacity(0.11))
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.36), Color.white.opacity(0.14)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 0.75
                            )
                    )
                    .shadow(color: Color.black.opacity(0.48), radius: 12, x: 0, y: 8)
            )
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
}
