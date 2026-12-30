import SwiftUI
import ViaduktKit

struct LogView: View {
    @Environment(AppModel.self) private var model
    @State private var level = LogLine.Level.info
    @State private var search = ""

    private var lines: [LogLine] {
        model.log.filter { $0.level >= level && (search.isEmpty || "\($0.message) \($0.details)".localizedCaseInsensitiveContains(search)) }
    }

    var body: some View {
        List(lines.reversed()) { line in
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                Text(line.date, format: .dateTime.hour().minute().second()).monospacedDigit().foregroundStyle(.secondary)
                symbol(line.level)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: line.message)
                    if !line.details.isEmpty { Text(verbatim: line.details).font(.caption.monospaced()).foregroundStyle(.secondary) }
                }
                .textSelection(.enabled)
            }
            .contextMenu { Button("Copy Line") { model.copy(text(line)) } }
        }
        .overlay {
            if model.log.isEmpty {
                ContentUnavailableView("No Entries", systemImage: "text.alignleft", description: Text("The log of Nebula appears here as soon as you connect. It is not saved."))
            } else if lines.isEmpty {
                ContentUnavailableView.search
            }
        }
        .searchable(text: $search)
        .toolbar {
            Picker("Show", selection: $level) {
                Text("All Entries").tag(LogLine.Level.info)
                Text("Warnings and Errors").tag(LogLine.Level.warning)
            }
            Button("Copy Log", systemImage: "doc.on.doc") { model.copy(lines.map(text).joined(separator: "\n")) }
                .help(Text("Copy Log")).disabled(lines.isEmpty)
        }
        .task {
            while !Task.isCancelled {
                await model.updateLog()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func text(_ line: LogLine) -> String { "\(line.date.ISO8601Format()) \(line.level.rawValue) \(line.message) \(line.details)" }

    private func symbol(_ level: LogLine.Level) -> some View {
        switch level {
        case .error: Image(systemName: "xmark.octagon.fill").foregroundStyle(Theme.critical).accessibilityLabel(Text("Error"))
        case .warning: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.warning).accessibilityLabel(Text("Warning"))
        default: Image(systemName: "info.circle").foregroundStyle(Color.secondary).accessibilityLabel(Text("Info"))
        }
    }
}
