import Foundation

public struct LogLine: Codable, Equatable, Identifiable, Sendable {
    public enum Level: String, Codable, Sendable, Comparable {
        case debug, info, warning, error

        private var rank: Int { [.debug: 0, .info: 1, .warning: 2, .error: 3][self] ?? 0 }
        public static func < (a: Level, b: Level) -> Bool { a.rank < b.rank }
    }

    public var id: Int
    public var date: Date
    public var level: Level
    public var message: String
    public var details: String

    public init(id: Int, date: Date, level: Level, message: String, details: String = "") {
        self.id = id
        self.date = date
        self.level = level
        self.message = message
        self.details = details
    }

    /// Nebula writes one JSON object per line. Before it has read its configuration it writes plain text, and that is always an error.
    init(id: Int, raw: String, now: Date = .now) {
        guard var fields = (try? JSONSerialization.jsonObject(with: Data(raw.utf8))) as? [String: Any], let message = fields["msg"] as? String else {
            self.init(id: id, date: now, level: .error, message: raw)
            return
        }
        let level: Level =
            switch (fields["level"] as? String ?? "").uppercased() {
            case "ERROR", "FATAL", "PANIC": .error
            case "WARN", "WARNING": .warning
            case "DEBUG", "TRACE": .debug
            default: .info
            }
        let date = (fields["time"] as? String).flatMap { try? Date($0, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) } ?? now
        for known in ["msg", "level", "time"] { fields[known] = nil }
        self.init(id: id, date: date, level: level, message: message, details: Self.text(fields))
    }

    private static func text(_ fields: [String: Any]) -> String {
        fields.sorted { $0.key < $1.key }.map { "\($0.key)=\(value($0.value))" }.joined(separator: " ")
    }

    private static func value(_ value: Any) -> String {
        switch value {
        case let text as String: text
        case let list as [Any]: "[" + list.map(Self.value).joined(separator: " ") + "]"
        case let fields as [String: Any]: "{" + text(fields) + "}"
        case is NSNull: "–"
        default: "\(value)"
        }
    }
}
