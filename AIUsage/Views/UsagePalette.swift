import AppKit
import SwiftUI

enum UsagePalette {
    static let accent = Color(nsColor: .systemBlue)
    static let normalUsage = Color(nsColor: .systemTeal)
    static let success = Color(nsColor: .systemGreen)
    static let warning = Color(nsColor: .systemOrange)
    static let critical = Color(nsColor: .systemRed)

    /// Lifts a card slightly off the panel: brighter in light mode, a touch
    /// lighter in dark mode.
    static let surfaceFill = adaptive(
        light: NSColor.white.withAlphaComponent(0.55),
        dark: NSColor.white.withAlphaComponent(0.06)
    )
    /// The hairline that marks a card's edge in place of a shadow.
    static let surfaceStroke = adaptive(
        light: NSColor.black.withAlphaComponent(0.08),
        dark: NSColor.white.withAlphaComponent(0.1)
    )

    private static func adaptive(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        })
    }
}

extension View {
    /// A card inside the menu bar panel. The panel is already glass, so
    /// cards use a faint fill and a hairline edge rather than nested glass,
    /// whose shadow and dark rim make the panel look muddy.
    func panelSurface<S: InsettableShape>(
        _ fill: some ShapeStyle = UsagePalette.surfaceFill,
        in shape: S
    ) -> some View {
        background(fill, in: shape)
            .overlay {
                shape.strokeBorder(UsagePalette.surfaceStroke, lineWidth: 0.5)
            }
    }
}
