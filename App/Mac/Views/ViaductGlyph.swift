import AppKit
import SwiftUI
import ViaduktKit

/// The sign of the app: a bridge with three arches. Without a connection the middle one is missing.
enum ViaductGlyph {
    /// One of the three arches, `index` from 0 to 2. The origin is at the bottom left.
    static func arch(_ index: Int, in rect: CGRect) -> CGPath {
        let width = rect.width / 3, x = rect.minX + CGFloat(index) * width
        let opening = width * 0.62, radius = opening / 2, middle = x + width / 2
        let spring = rect.minY + rect.height * 0.32
        let path = CGMutablePath()
        path.move(to: CGPoint(x: x, y: rect.minY))
        path.addLine(to: CGPoint(x: x, y: rect.maxY))
        path.addLine(to: CGPoint(x: x + width, y: rect.maxY))
        path.addLine(to: CGPoint(x: x + width, y: rect.minY))
        path.addLine(to: CGPoint(x: middle + radius, y: rect.minY))
        path.addLine(to: CGPoint(x: middle + radius, y: spring))
        path.addArc(center: CGPoint(x: middle, y: spring), radius: radius, startAngle: 0, endAngle: .pi, clockwise: false)
        path.addLine(to: CGPoint(x: middle - radius, y: rect.minY))
        path.closeSubpath()
        return path
    }

    /// How visible the middle arch is.
    static func middle(_ state: ConnectionState) -> CGFloat {
        switch state {
        case .connected: 1
        case .connecting, .noAnswer: 0.4
        case .disconnected: 0
        }
    }

    static func menuBarImage(_ state: ConnectionState, description: String) -> NSImage {
        let image = NSImage(size: Theme.Size.menuBarIcon, flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let bridge = rect.insetBy(dx: 0.5, dy: 1)
            for index in 0..<3 {
                context.setFillColor(NSColor.black.withAlphaComponent(index == 1 ? middle(state) : 1).cgColor)
                context.addPath(arch(index, in: bridge))
                context.fillPath()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = description
        return image
    }
}

struct ViaductView: View {
    var state: ConnectionState

    var body: some View {
        Canvas { context, size in
            context.translateBy(x: 0, y: size.height)
            context.scaleBy(x: 1, y: -1)
            for index in 0..<3 {
                context.opacity = index == 1 ? ViaductGlyph.middle(state) : 1
                context.fill(Path(ViaductGlyph.arch(index, in: CGRect(origin: .zero, size: size))), with: .foreground)
            }
        }
        .frame(width: Theme.Size.glyph.width, height: Theme.Size.glyph.height)
        .accessibilityHidden(true)
    }
}
