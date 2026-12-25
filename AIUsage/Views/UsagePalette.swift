import AppKit
import SwiftUI

enum UsagePalette {
    static let accent = Color(nsColor: .systemBlue)
    static let normalUsage = Color(nsColor: .systemTeal)
    static let success = Color(nsColor: NSColor(name: nil) { appearance in
        switch appearance.bestMatch(from: [.darkAqua, .aqua]) {
        case .darkAqua:
            NSColor(srgbRed: 0.18, green: 0.76, blue: 0.42, alpha: 1)
        default:
            NSColor(srgbRed: 0.08, green: 0.48, blue: 0.24, alpha: 1)
        }
    })
    static let warning = Color(nsColor: NSColor(name: nil) { appearance in
        switch appearance.bestMatch(from: [.darkAqua, .aqua]) {
        case .darkAqua:
            NSColor.systemOrange
        default:
            NSColor(srgbRed: 0.72, green: 0.31, blue: 0.0, alpha: 1)
        }
    })
    static let critical = Color(nsColor: .systemRed)

    static func cardGlassTint(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color.black.opacity(0.42)
            : Color.black.opacity(0.08)
    }

    static func floatingControlGlassTint(
        for colorScheme: ColorScheme
    ) -> Color {
        colorScheme == .dark
            ? Color.black.opacity(0.58)
            : Color.black.opacity(0.14)
    }
}
