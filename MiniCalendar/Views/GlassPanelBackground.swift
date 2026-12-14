import AppKit
import SwiftUI

/// Native frosted glass with an opaque accessibility fallback.
struct GlassPanelBackground: View {
    @Environment(\.calendarTheme) private var theme
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ThemeColors private var palette

    private var isDark: Bool { colorScheme == .dark }
    private let radius: CGFloat = 16

    var body: some View {
        ZStack {
            if theme != .glass || reduceTransparency {
                palette.background
            } else {
                BackdropMaterial()
                LinearGradient(
                    colors: isDark
                        ? [Color(hex: "334155").opacity(0.42), Color(hex: "131C2B").opacity(0.58)]
                        : [Color.white.opacity(0.60), Color(hex: "DCE8F5").opacity(0.32)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
            if theme == .paper {
                PaperGrain()
                    .foregroundColor(palette.foreground.opacity(isDark ? 0.035 : 0.045))
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(theme == .glass ? Color.white.opacity(isDark ? 0.12 : 0.65) : palette.border, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .allowsHitTesting(false)
    }
}

/// Fixed, faint flecks suggest paper without animated noise or external image assets.
private struct PaperGrain: View {
    var body: some View {
        Canvas { context, size in
            var dots = Path()
            for row in stride(from: 0, through: Int(size.height), by: 4) {
                for column in stride(from: 0, through: Int(size.width), by: 4) {
                    let seed = (column * 73 + row * 137) % 97
                    if seed % 3 == 0 {
                        let x = CGFloat(column) + CGFloat(seed % 7) / 3
                        let y = CGFloat(row) + CGFloat(seed % 11) / 4
                        dots.addEllipse(in: CGRect(x: x, y: y, width: 0.65, height: 0.65))
                    }
                }
            }
            context.fill(dots, with: .foreground)
        }
        .accessibilityHidden(true)
    }
}

private struct BackdropMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

