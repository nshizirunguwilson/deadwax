import Foundation

/// The first part of an HTTP request: the line and the headers.
nonisolated struct HTTPHead: Equatable, Sendable {
    var method: String
    var path: String
    var query: [String: String]
    var headers: [String: String]

    var length: Int? { headers["content-length"].flatMap { Int($0) }.flatMap { $0 >= 0 ? $0 : nil } }

    init?(_ data: Data) {
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        let lines = text.components(separatedBy: "\r\n")
        let first = lines[0].split(separator: " ")
        guard first.count == 3, first[2].hasPrefix("HTTP/1") else { return nil }
        method = String(first[0])
        let parts = URLComponents(string: String(first[1]))
        path = parts?.path ?? ""
        query = Dictionary((parts?.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
        headers = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
    }

    /// The file name alone. Folders, hidden dots and control characters are dropped.
    static func safeName(_ name: String) -> String? {
        let last = name.components(separatedBy: CharacterSet(charactersIn: "/\\")).last ?? ""
        let clean = String(last.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) })
            .trimmingCharacters(in: .whitespaces)
        guard !clean.isEmpty, !clean.hasPrefix("."), clean.utf8.count <= 400 else { return nil }
        return clean
    }
}
