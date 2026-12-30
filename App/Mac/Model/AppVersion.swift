import SwiftUI

enum AppVersion {
    /// For example “1.2.0r37”, read from the running app.
    static let label: String = {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        return "\(version)r\(build)"
    }()
}

extension View {
    /// Version at the bottom right of the window.
    func versionFooter() -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            Text(verbatim: AppVersion.label)
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.horizontal, Theme.Space.m)
                .padding(.vertical, Theme.Space.xs)
                .background(.bar)
                .accessibilityLabel(Text("Version \(AppVersion.label)"))
        }
    }
}

/// The pages about the app on the web, in the language the app is shown in. Their source is the project thalmann.de.
enum Website {
    static let help = page(german: "apps/viadukt/", english: "en/apps/viadukt/", section: (german: "hilfe", english: "help"))
    static let privacy = page(german: "apps/viadukt/", english: "en/apps/viadukt/", section: (german: "datenschutz", english: "privacy"))

    private static func page(german: String, english: String, section: (german: String, english: String)) -> URL {
        let isGerman = Bundle.main.preferredLocalizations.first?.hasPrefix("de") == true
        return URL(string: "https://thalmann.de/\(isGerman ? german : english)#\(isGerman ? section.german : section.english)")!
    }
}
