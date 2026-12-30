import SwiftUI

/// Colors, spacing and sizes of the app. Whatever is not a system default is here and nowhere else.
enum Theme {
    enum Space {
        static let xs: CGFloat = 4, s: CGFloat = 8, m: CGFloat = 12, l: CGFloat = 16
    }

    enum Size {
        static let window = NSSize(width: 760, height: 610)
        static let smallestWindow = NSSize(width: 640, height: 440)
        static let glyph = CGSize(width: 54, height: 40)
        static let menuBarIcon = NSSize(width: 19, height: 14)
    }

    // Never the only sign: a symbol or a word always says the same.
    static let positive = Color.green
    static let warning = Color.orange
    static let critical = Color.red
}
