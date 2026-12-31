import Foundation

/// Ein Webradio-Sender: aus dem Verzeichnis oder von Hand eingetragen.
struct RadioStation: Codable, Identifiable, Equatable {
    let name: String
    let url: URL
    /// Ländercode, z. B. „FR“
    var country: String?
    /// z. B. „MP3 · 128 kbit/s“
    var quality: String?

    var id: String { url.absoluteString }

    /// Ein bis zwei Buchstaben für die Kachel, z. B. „FR“ für „Fun Radio“
    var initials: String {
        let words = name.split { !$0.isLetter && !$0.isNumber }
        guard let first = words.first else { return "♪" }
        if words.count > 1 { return (String(first.prefix(1)) + String(words[1].prefix(1))).uppercased() }
        return String(first.prefix(2)).uppercased()
    }

    var countryName: String? {
        country.flatMap { Locale(identifier: "de_DE").localizedString(forRegionCode: $0) }
    }

    /// Bleibt der Sender beim ersten Start leer, wäre der Tab nutzlos – deshalb ein Anfang.
    static let defaults = [
        RadioStation(name: "Fun Radio", url: URL(string: "https://icecast.funradio.fr/fun-1-44-128")!,
                     country: "FR", quality: "MP3 · 128 kbit/s"),
    ]

    /// Für `--radio-demo`
    static let demo = defaults + [
        RadioStation(name: "1LIVE", url: URL(string: "https://wdr-1live-live.icecastssl.wdr.de/wdr/1live/live/mp3/128/stream.mp3")!, country: "DE"),
        RadioStation(name: "WDR 1Live Diggi", url: URL(string: "http://wdr-1live-diggi.icecast.wdr.de/wdr/1live/diggi/mp3/128/stream.mp3")!, country: "DE"),
        RadioStation(name: "Ein Sender mit ziemlich langem Namen aus dem Verzeichnis", url: URL(string: "https://example.com/a")!),
        RadioStation(name: "Deutschlandfunk", url: URL(string: "https://example.com/b")!, country: "DE"),
    ]

    /// Eingabe wie „https://…/stream.mp3“ als eigener Sender (nil, wenn es keine Adresse ist)
    init?(address: String) {
        let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host(), host.contains(".") else { return nil }
        self.init(name: host.hasPrefix("www.") ? String(host.dropFirst(4)) : host, url: url)
    }

    init(name: String, url: URL, country: String? = nil, quality: String? = nil) {
        self.name = name
        self.url = url
        self.country = country
        self.quality = quality
    }
}

/// Sendersuche im freien Verzeichnis radio-browser.info.
/// Übertragen werden nur der Suchbegriff bzw. für „Beliebt“ das Land, keine Kennung und keine Favoriten.
enum RadioDirectory {
    private static let hosts = ["de1.api.radio-browser.info", "all.api.radio-browser.info"]

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.httpAdditionalHeaders = ["User-Agent": "WebRadio/1.0"]
        return URLSession(configuration: config)
    }()

    static func search(name: String) async throws -> [RadioStation] {
        try await load([URLQueryItem(name: "name", value: name)])
    }

    static func popular(country: String) async throws -> [RadioStation] {
        try await load([URLQueryItem(name: "countrycode", value: country)])
    }

    private static func load(_ filter: [URLQueryItem]) async throws -> [RadioStation] {
        var lastError: Error = URLError(.badURL)
        for host in hosts {
            var parts = URLComponents()
            parts.scheme = "https"
            parts.host = host
            parts.path = "/json/stations/search"
            parts.queryItems = filter + [
                URLQueryItem(name: "hidebroken", value: "true"), URLQueryItem(name: "order", value: "clickcount"),
                URLQueryItem(name: "reverse", value: "true"), URLQueryItem(name: "limit", value: "60"),
            ]
            // „+“ gilt in Abfragen als Leerzeichen, URLComponents lässt es aber stehen
            parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
            guard let url = parts.url else { continue }
            do {
                let (data, response) = try await session.data(from: url)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
                return stations(from: data)
            } catch {
                if Task.isCancelled { throw CancellationError() }
                lastError = error
            }
        }
        throw lastError
    }

    private struct Entry: Decodable {
        let name: String
        let url_resolved: String?
        let url: String?
        let codec: String?
        let bitrate: Int?
        let hls: Int?
        let countrycode: String?
    }

    /// Nur, was macOS abspielen kann (kein Ogg/Opus/FLAC), ohne Doppelte; `https` geht vor `http`.
    static func stations(from data: Data) -> [RadioStation] {
        guard let entries = try? JSONDecoder().decode([Entry].self, from: data) else { return [] }
        var result: [RadioStation] = []
        var positions: [String: Int] = [:]
        for entry in entries {
            let codec = (entry.codec ?? "").uppercased()
            guard entry.hls == 1 || codec.hasPrefix("MP3") || codec.hasPrefix("AAC") else { continue }
            let address = [entry.url_resolved, entry.url].compactMap { $0 }.first { !$0.isEmpty } ?? ""
            let name = entry.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, let url = URL(string: address), let scheme = url.scheme?.lowercased(),
                  ["http", "https"].contains(scheme) else { continue }
            var quality = [String]()
            if codec.hasPrefix("MP3") || codec.hasPrefix("AAC") { quality.append(codec) }
            if let rate = entry.bitrate, rate > 0 { quality.append("\(rate) kbit/s") }
            let station = RadioStation(name: name, url: url,
                                       country: entry.countrycode.flatMap { $0.isEmpty ? nil : $0 },
                                       quality: quality.isEmpty ? nil : quality.joined(separator: " · "))
            let key = address.replacingOccurrences(of: "\(scheme)://", with: "", options: [.anchored, .caseInsensitive])
            if let i = positions[key] {
                if scheme == "https" { result[i] = station }
            } else {
                positions[key] = result.count
                result.append(station)
            }
        }
        return result
    }
}
