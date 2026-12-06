import Foundation

enum FileOutput {
    /// Ordner des Originals, oder Downloads, wenn dort nicht geschrieben werden darf.
    static func directory(for input: URL) -> URL {
        let dir = input.deletingLastPathComponent()
        if FileManager.default.isWritableFile(atPath: dir.path) { return dir }
        return FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
    }

    /// „Name.ext“, bei Bedarf „Name 2.ext“, „Name 3.ext“ … – überschreibt nie.
    static func unique(in directory: URL, name: String, ext: String) -> URL {
        let fm = FileManager.default
        func make(_ base: String) -> URL {
            ext.isEmpty ? directory.appendingPathComponent(base) : directory.appendingPathComponent(base).appendingPathExtension(ext)
        }
        var candidate = make(name)
        var counter = 2
        while fm.fileExists(atPath: candidate.path) {
            candidate = make("\(name) \(counter)")
            counter += 1
        }
        return candidate
    }

    static func size(of url: URL) -> Int64 {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? 0
    }

    static func formatSize(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

struct ToolError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
