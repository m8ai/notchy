import Foundation

/// Ein gemerkter Eintrag: Link, Notiz oder Idee, mit Tags.
struct LaterItem: Identifiable, Codable, Equatable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case link, note, idea
        var id: String { rawValue }

        var title: String {
            switch self {
            case .link: "Link"
            case .note: "Notiz"
            case .idea: "Idee"
            }
        }

        var pluralTitle: String {
            switch self {
            case .link: "Links"
            case .note: "Notizen"
            case .idea: "Ideen"
            }
        }

        var systemImage: String {
            switch self {
            case .link: "link"
            case .note: "note.text"
            case .idea: "lightbulb"
            }
        }
    }

    let id: UUID
    var kind: Kind
    /// Bei Links die Adresse, sonst der Inhalt
    var text: String
    /// Bei Links der Seitentitel (geladen oder selbst eingegeben)
    var title: String?
    /// Kleingeschrieben, ohne „#“
    var tags: [String]
    let created: Date
    var updated: Date

    init(kind: Kind, text: String, title: String? = nil, tags: [String], date: Date = Date()) {
        id = UUID()
        self.kind = kind
        self.text = text
        self.title = title
        self.tags = tags
        created = date
        updated = date
    }

    var url: URL? {
        guard kind == .link else { return nil }
        return URL(string: text)
    }

    /// Erste Zeile in der Liste
    var headline: String {
        switch kind {
        case .link:
            if let title, !title.isEmpty { return title }
            return url?.host().map { $0.replacingOccurrences(of: "www.", with: "", options: .anchored) } ?? text
        case .note, .idea:
            return text.split(separator: "\n", omittingEmptySubsequences: true).first
                .map { String($0).trimmingCharacters(in: .whitespaces) } ?? text
        }
    }

    /// Zweite Zeile in der Liste
    var detail: String {
        switch kind {
        case .link:
            guard let url else { return "" }
            let host = (url.host() ?? "").replacingOccurrences(of: "www.", with: "", options: .anchored)
            let path = url.path() == "/" ? "" : url.path()
            return host + path
        case .note, .idea:
            let lines = text.split(separator: "\n", omittingEmptySubsequences: true)
            return lines.dropFirst().joined(separator: " ").trimmingCharacters(in: .whitespaces)
        }
    }

    /// Passt der Eintrag zur Suche? Alle Wörter müssen vorkommen;
    /// Wörter mit „#“ müssen einem Tag entsprechen (Anfang reicht).
    func matches(_ query: String) -> Bool {
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return true }
        let haystack = [title ?? "", text, kind.title, kind.pluralTitle, tags.joined(separator: " ")]
            .joined(separator: "\n")
        return words.allSatisfy { word in
            if word.hasPrefix("#"), word.count > 1 {
                let tag = word.dropFirst().lowercased()
                return tags.contains { $0.hasPrefix(tag) }
            }
            return haystack.localizedCaseInsensitiveContains(word)
        }
    }
}

/// Zerlegt eine Schnelleingabe wie „Guter Artikel https://… #lesen #swift“.
struct LaterInput: Equatable {
    var text: String
    var tags: [String]
    /// Gefundene Adresse (genau eine)
    var url: URL?
    /// Text neben der Adresse, wird bei Links zum Titel
    var remainder: String

    private static let tagPattern = try! NSRegularExpression(
        pattern: #"(?<![\p{L}\p{N}_/&#])#([\p{L}\p{N}_-]+)"#)
    private static let linkDetector = try! NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    init(_ raw: String) {
        let text: String
        var tags: [String] = []
        // Adressen zuerst suchen, damit „#anker“ in URLs kein Tag wird
        let ns = raw as NSString
        let links = Self.linkDetector.matches(in: raw, range: NSRange(location: 0, length: ns.length))
            .filter { $0.url != nil && $0.url?.scheme != "mailto" }
        let linkRanges = links.map(\.range)

        let tagMatches = Self.tagPattern.matches(in: raw, range: NSRange(location: 0, length: ns.length))
            .filter { match in !linkRanges.contains { NSIntersectionRange($0, match.range).length > 0 } }
        for match in tagMatches {
            let tag = ns.substring(with: match.range(at: 1)).lowercased()
            if !tags.contains(tag) { tags.append(tag) }
        }
        // Tags aus dem Text entfernen (von hinten, damit die Bereiche stimmen)
        let mutable = NSMutableString(string: raw)
        for match in tagMatches.reversed() {
            mutable.replaceCharacters(in: match.range, with: "")
        }
        text = Self.tidy(mutable as String)

        if links.count == 1, let match = links.first, let found = match.url {
            let original = ns.substring(with: match.range)
            // „example.com“ ohne Schema → https statt http
            if !original.contains("://"), found.scheme == "http",
               let secure = URL(string: "https://" + original) {
                url = secure
            } else {
                url = found
            }
            remainder = Self.tidy(text.replacingOccurrences(of: original, with: ""))
                .trimmingCharacters(in: CharacterSet(charactersIn: "–—-:|·").union(.whitespaces))
        } else {
            url = nil
            remainder = text
        }
        self.text = text
        self.tags = tags
    }

    /// Mehrfache Leerzeichen zusammenfassen, Zeilenumbrüche behalten
    private static func tidy(_ s: String) -> String {
        s.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ") }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Tags aus einem Feld wie „swift, lesen #ideen“
    static func tags(fromField field: String) -> [String] {
        var result: [String] = []
        for part in field.split(whereSeparator: { $0 == "," || $0.isWhitespace }) {
            let tag = part.trimmingCharacters(in: CharacterSet(charactersIn: "#")).lowercased()
            if !tag.isEmpty, !result.contains(tag) { result.append(tag) }
        }
        return result
    }
}
