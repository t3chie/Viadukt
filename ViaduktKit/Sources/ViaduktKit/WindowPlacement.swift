import CoreGraphics

public enum WindowPlacement {
    /// Moves and shrinks a window frame so that it is completely visible on one display.
    ///
    /// A frame that already fits stays where it is. Otherwise the display that shows most of the window wins, and the main
    /// display if the window is on none of them, for example after a monitor was unplugged or the resolution changed.
    /// - Parameter displays: the usable areas, without menu bar and Dock.
    public static func fitted(_ frame: CGRect, displays: [CGRect], main: CGRect?) -> CGRect {
        guard let first = displays.first, !displays.contains(where: { $0.contains(frame) }) else { return frame }
        func visibleArea(_ display: CGRect) -> CGFloat {
            let part = display.intersection(frame)
            return part.isNull ? 0 : part.width * part.height
        }
        let best = displays.max { visibleArea($0) < visibleArea($1) } ?? first
        let display = visibleArea(best) > 0 ? best : main ?? first
        let width = min(frame.width, display.width), height = min(frame.height, display.height)
        return CGRect(
            x: min(max(frame.minX, display.minX), display.maxX - width),
            y: min(max(frame.minY, display.minY), display.maxY - height),
            width: width, height: height)
    }
}
