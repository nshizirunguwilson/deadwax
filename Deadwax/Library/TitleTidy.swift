import Foundation

/// Turns a messy file name or video title into a song title and an artist.
/// Works on words only; the audio file is never touched.
nonisolated enum TitleTidy {
    struct Result: Equatable, Sendable {
        var title: String
        var artist: String?
    }

    static func tidy(fileName: String, tagTitle: String? = nil, tagArtist: String? = nil,
                     knownArtists: Set<String> = []) -> Result {
        let stem = (fileName as NSString).deletingPathExtension
        let raw = [tagTitle, stem].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty } ?? fileName
        var channel = tagArtist.map(tidyArtist).flatMap { $0.isEmpty ? nil : $0 }

        // Fancy letters some uploaders use become ordinary ones.
        var text = raw.precomposedStringWithCompatibilityMapping
            .replacingOccurrences(of: "__", with: " // ").replacingOccurrences(of: "_", with: " | ")
        text = text.replacingOccurrences(of: "[\u{2013}\u{2014}]", with: "-", options: .regularExpression)
        text = text.replacingOccurrences(of: #"\s+//\s*|//\s+"#, with: " - ", options: .regularExpression)
        text = text.replacingOccurrences(of: #"\s#\w+"#, with: "", options: .regularExpression)

        // "Artist - Title - ArtistVEVO": downloads often end with the uploader. Drop it, and trust it as the artist.
        let parts = text.components(separatedBy: " - ").map(trim).filter { !$0.isEmpty }
        if parts.count > 2, let last = parts.last {
            let uploader = tidyArtist(last), rest = parts.dropLast()
            let named = rest.contains { same(stripNoise($0), uploader) }
            if named || last.lowercased().hasSuffix("vevo") {
                if named, !rest.contains(where: { same(stripNoise($0), channel) }) { channel = uploader }
                text = rest.joined(separator: " - ")
            }
        }
        text = stripNoise(text)

        // "Title | choir | concert": the first part carries the song.
        let bars = text.components(separatedBy: "|").map(trim).filter { !$0.isEmpty }
        text = bars.first ?? text

        var title = text
        var artist = channel

        if let (left, right) = split(text, pattern: #"(?i)\s+(?:soundtrack|music|song) by\s+"#) {
            title = split(left, pattern: #"\s+-\s+"#)?.0 ?? left
            artist = tidyArtist(right)
        } else if let (left, right) = split(text, pattern: #"\s+-\s+|\s+-(?=\S)|(?<=\S)-\s+"#) {
            let artistIsRight = groupName(right) && !groupName(left) || same(right, channel) && !same(left, channel)
                || (knownArtists.contains(key(right)) && !knownArtists.contains(key(left)))
            title = artistIsRight ? right.isEmpty ? left : left : right
            artist = tidyArtist(artistIsRight ? right : left)
        } else if let (left, right) = split(text, pattern: #"(?i)\s+by\s+"#), isName(right, after: left) {
            title = left
            artist = tidyArtist(right)
        } else if let channel, text.lowercased().hasPrefix(channel.lowercased() + " ") {
            title = String(text.dropFirst(channel.count))
        }

        title = casing(trim(stripNoise(title)))
        if title.isEmpty { title = casing(trim(stem)) }
        if title.isEmpty { title = stem.isEmpty ? "Untitled" : stem }
        let finalArtist = artist.map { casing(trim($0)) }
        return Result(title: title, artist: finalArtist?.isEmpty == false ? finalArtist : channel)
    }

    // MARK: Pieces

    private static let noiseWords = #"official|video|videos|audio|lyric|lyrics|visuali[sz]er|music video|clip|hd|hq|4k|mv|m/v|full|version officielle"#

    static func stripNoise(_ s: String) -> String {
        var t = s
        // (Official Music Video), [Lyrics], (OFFICIAL VIDEO 2016)
        t = t.replacingOccurrences(of: #"(?i)[\(\[][^\)\]]*\b(official|video|audio|lyrics?|visuali[sz]er|hd|hq|4k|mv)\b[^\)\]]*[\)\]]"#,
                                   with: " ", options: .regularExpression)
        // The same words left loose at the end of a name.
        let tail = #"(?i)[\s\-:,|]+(?:(?:the\s+)?(?:official|music|lyrics?|audio|visuali[sz]er|video|videos|hd|hq|4k|only|clip)\b[\s\.]*)*(?:official|lyrics?|audio|visuali[sz]er|video|videos|hd|hq|4k)\s*(?:only|clip|4k|hd)?\s*\(?(?:19|20)?(?:\d\d)?\)?\s*$"#
        t = t.replacingOccurrences(of: tail, with: "", options: .regularExpression)
        // "Official Video feat.X" with the noise in the middle.
        t = t.replacingOccurrences(of: #"(?i)\s+official\s+(?:music\s+|lyrics?\s+)?(?:video|audio|visuali[sz]er)\b"#, with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: #"\(\s*\)|\[\s*\]"#, with: "", options: .regularExpression)
        return trim(t)
    }

    static func tidyArtist(_ s: String) -> String {
        var t = s.precomposedStringWithCompatibilityMapping.replacingOccurrences(of: #"(?i)\s*-\s*topic$"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: #"(?i)\s*vevo$"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: #"(?i)\s+(official|tv|channel)$"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: #"(?i)(?<=\w \w{1,20})\s+(rwanda|rw)$"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: #"\s*:\s.*$"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "^@", with: "", options: .regularExpression)
        // OliviaRodrigo to Olivia Rodrigo, only when it is one joined word from a VEVO channel.
        if s.lowercased().hasSuffix("vevo"), !t.contains(" ") {
            t = t.replacingOccurrences(of: #"(?<=[a-z])(?=[A-Z])"#, with: " ", options: .regularExpression)
        }
        return trim(t)
    }

    static func key(_ s: String) -> String {
        s.lowercased().folding(options: .diacriticInsensitive, locale: nil).filter { $0.isLetter || $0.isNumber }
    }

    private static func same(_ a: String, _ b: String?) -> Bool {
        guard let b else { return false }
        let x = key(a), y = key(b)
        guard x.count > 2, y.count > 2 else { return x == y }
        return x == y || y.hasPrefix(x) || x.hasPrefix(y)
    }

    /// "Holy Nation Choir" is who sings, never what is sung.
    static func groupName(_ s: String) -> Bool {
        s.range(of: #"(?i)\b(choir|chorale|worship|band|singers|orchestra|all stars)\b"#, options: .regularExpression) != nil
    }

    /// Keeps "Stand by Me" and "Day by Day" whole.
    private static func isName(_ right: String, after left: String) -> Bool {
        let common: Set<String> = ["me", "you", "my", "your", "the", "a", "his", "her", "him", "us", "now", "myself", "yourself"]
        let first = right.lowercased().split(separator: " ").first.map(String.init) ?? ""
        return !common.contains(first) && key(left).hasSuffix(key(right)) == false
    }

    private static func split(_ s: String, pattern: String) -> (String, String)? {
        guard let r = s.range(of: pattern, options: .regularExpression) else { return nil }
        let left = trim(String(s[..<r.lowerBound])), right = trim(String(s[r.upperBound...]))
        return left.isEmpty || right.isEmpty ? nil : (left, right)
    }

    static func trim(_ s: String) -> String {
        s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " -|:,_\"").union(.whitespacesAndNewlines))
    }

    /// Calms names written all in capitals and lifts names written all in small letters.
    static func casing(_ s: String) -> String {
        let letters = s.filter(\.isLetter)
        guard letters.count > 3 else { return s }
        let shouting = letters.allSatisfy(\.isUppercase), whispering = letters.allSatisfy(\.isLowercase)
        guard shouting || whispering else { return s }
        return s.split(separator: " ").map { word in
            let low = word.lowercased()
            if low.contains(where: \.isNumber) { return String(word) }
            guard let i = low.firstIndex(where: \.isLetter) else { return low }
            return low[..<i] + low[i].uppercased() + low[low.index(after: i)...]
        }.joined(separator: " ")
    }
}
