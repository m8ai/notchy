import Foundation

struct ClipboardEntry: Codable, Identifiable, Equatable {
    enum Kind: String, Codable {
        case text
        case image
    }

    let id: UUID
    let kind: Kind
    var text: String?
    /// Dateiname im Bilder-Ordner (nur bei `.image`)
    var imageFileName: String?
    var imagePixelWidth: Int?
    var imagePixelHeight: Int?
    /// Hash des Inhalts zur Duplikaterkennung
    let fingerprint: String
    var date: Date
}
