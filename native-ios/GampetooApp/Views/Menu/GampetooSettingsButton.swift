import SwiftUI

/// Port of `src/components/settings/SettingsButton.tsx`.
///
/// 40x40 circular static glass chip (`.glass-chip .glass-static`, iOS skin) with a white
/// 18pt gear glyph. Accessibility label "تنظیمات". The web `Settings` lucide icon maps to
/// the SF Symbol `gearshape` (outline weight, like lucide's stroke style).
public struct GampetooSettingsButton: View {
    private let action: () -> Void

    public init(action: @escaping () -> Void) {
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Image(systemName: "gearshape")
                .font(.system(size: 18, weight: .regular))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .gampetooGlassChip(cornerRadius: 20)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("تنظیمات")
    }
}
