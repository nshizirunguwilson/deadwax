import Foundation

/// Looks through the library for messy details and suggests better ones. It only suggests: nothing changes until you say so.
/// Everything it knows comes from your own songs and their file names. Nothing is looked up online.
nonisolated enum Cleanup {
    enum Kind: String, CaseIterable, Sendable { case missing, swapped, spelling, title, double }

    struct Fix: Hashable, Sendable {
        let song: UUID
        var title: String
        var artist: String
    }

    struct Finding: Identifiable, Hashable, Sendable {
        let kind: Kind
        /// The songs it is about, with the details they would get. Empty suggestions keep what is there.
        var fixes: [Fix]
        /// The ways one artist is written, best first. Only for `spelling`.
        var names: [String] = []
        /// False when there is nothing to suggest, only something to fill in or decide.
        var ready = true

        /// Stays the same as long as the suggestion does, so a skipped one does not come back.
        var id: String {
            let songs = fixes.map(\.song.uuidString).sorted().joined(separator: ",")
            return kind == .double || !ready ? "\(kind.rawValue):\(songs)" : "\(kind.rawValue):\(songs):\(fixes.map { $0.title + "/" + $0.artist }.sorted().joined(separator: ","))"
        }

        /// The same fixes with the artist written another way.
        func written(_ name: String) -> [Fix] { kind == .spelling ? fixes.map { var f = $0; f.artist = name; return f } : fixes }
    }

    static func look(at songs: [Song], skipped: Set<String> = []) -> [Finding] {
        let known = Names(songs)
        var found: [Finding] = []
        var groups: [String: [Fix]] = [:], order: [String] = []

        for s in songs.sorted(by: { $0.title.localizedStandardCompare($1.title) == .orderedAscending }) {
            let (kind, fix) = suggest(s, known)
            if kind == .spelling {
                let k = known.home(fix.artist)
                if groups[k] == nil { order.append(k) }
                groups[k, default: []].append(fix)
            } else if let kind {
                found.append(Finding(kind: kind, fixes: [fix], ready: fix.artist != s.artist || fix.title != s.title))
            }
        }
        for k in order {
            // Songs that are right already come along, in case another spelling is chosen.
            let names = known.spellings(k), changing = Set(groups[k]!.map(\.song))
            let rest = names.count < 2 ? [] : songs.filter { !changing.contains($0.id) && known.home(lead($0.artist)) == k && guests($0.artist) == nil }
            found.append(Finding(kind: .spelling, fixes: groups[k]! + rest.map { Fix(song: $0.id, title: $0.title, artist: names[0]) }, names: names))
        }
        // The ones with an answer come before the ones you have to type.
        found = found.filter(\.ready) + found.filter { !$0.ready }
        found += doubles(songs)
        return found.filter { !skipped.contains($0.id) }
    }

    // MARK: One song

    private static func suggest(_ s: Song, _ known: Names) -> (Kind?, Fix) {
        var title = tidyTitle(s.title), artist = s.artist
        var kind: Kind? = title == s.title ? nil : .title
        let unknown = { artist == Song.unknownArtist }

        // A bracket that opens in the artist and closes in the title: one name was cut in two.
        if artist.contains("("), !artist.contains(")"), title.contains(")") {
            title = TitleTidy.trim(String(artist.prefix { $0 != "(" }))
            artist = Song.unknownArtist
            kind = .title
        }

        // The file name often still says who it is.
        if unknown(), let r = fromFile(s.originalName, title: title, known) { (title, artist, kind) = (r.title, r.artist, .missing) }

        if let (left, right) = tail(title) {
            if known.same(right, artist), !unknown() {
                // "Imigambi Yawe-Nice Ndatabaye" by Nice Ndatabaye.
                title = TitleTidy.casing(left); kind = kind ?? .title
            } else if unknown() {
                if known.has(right) || TitleTidy.groupName(right) || looksLikeName(right) {
                    title = TitleTidy.casing(left); artist = calmName(right); kind = .missing
                }
            } else if known.has(right), !known.shared(artist) {
                // "Amakorasi - Papi Clever & Dorcas" by Choruses Medley.
                title = "\(artist) - \(TitleTidy.casing(left))"; artist = right; kind = .swapped
            }
        }
        if kind != .swapped, !unknown(), !known.shared(artist), guests(artist) == nil, !TitleTidy.groupName(artist),
           // "Only you by Ben Kayiranga" already says who sings.
           title.range(of: " by ", options: .caseInsensitive) == nil,
           known.has(bare(title)) && !known.same(title, artist)
            // Song names have brackets, artists hardly ever do.
            || artist.hasSuffix(")") && !title.hasPrefix("(") && bare(title) == title
            || sentence(artist) && looksLikeName(bare(title)) {
            // "Lana Del Rey" by Art Deco. What stands in brackets stays with the song.
            let who = bare(title).components(separatedBy: " - ")[0], extra = title.dropFirst(who.count)
            (title, artist, kind) = (artist + extra, who, .swapped)
        }

        // Guests move next to the title, so all songs of one artist stay together.
        if let guest = guests(artist), known.shared(artist) || kind == .swapped {
            artist = lead(artist)
            // "Merci Pianist : Morning Worship 148": only the first part is the guest.
            let parts = guest.components(separatedBy: " : ").map(TitleTidy.casing)
            if guests(title) == nil { title += " (feat. \(parts[0]))" }
            if parts.count > 1 { title += " - " + parts.dropFirst().joined(separator: ", ") }
            kind = kind ?? .spelling
        }
        if unknown() { kind = kind ?? .missing } else if guests(artist) == nil {
            let best = known.best(artist)
            if best != artist { artist = best; kind = kind ?? .spelling }
        }
        if title.isEmpty { title = s.title }
        return (kind, Fix(song: s.id, title: title, artist: artist))
    }

    /// Takes out what is not part of the name: phone numbers, copy numbers, "Lyrics", "Copyright Reserved".
    static func tidyTitle(_ s: String) -> String {
        var t = s
        for junk in [#"\s*\(?\+?\d{9,}\)?"#, #"(?i)[\s,]*(?:(?:19|20)\d\d\s+)?(?:all\s+)?(?:copyrights?|rights)\s+reserved\s*$"#, #"(?i)^\s*(?:official\s+)?(?:lyrics?|audio|video)\s*[-:|]\s*"#,
                     #"(?i)\s*-\s*lyrics?\b(?=\s*[,\-]|\s*$)"#, #"(?i)\s+album\s+\d+(?:\s*,\s*(?:19|20)\d\d)?\s*$"#, #"(?<=\S)\s*\(\d\)\s*$"#] {
            t = t.replacingOccurrences(of: junk, with: "", options: .regularExpression)
        }
        return t == s || TitleTidy.trim(t).isEmpty ? s : TitleTidy.trim(t)
    }

    private static func fromFile(_ name: String, title: String, _ known: Names) -> (title: String, artist: String)? {
        let stem = TitleTidy.stripNoise((name as NSString).deletingPathExtension)
        func clean(_ s: String) -> String { TitleTidy.casing(TitleTidy.trim(TitleTidy.stripNoise(TitleTidy.trim(s)))) }
        let dashes = stem.components(separatedBy: " - ").map(clean).filter { $0.count > 1 }
        if dashes.count > 1 {
            // Files are mostly "Artist - Title", unless the right side is clearly who sings.
            let right = known.has(dashes[1]) || TitleTidy.groupName(dashes[1])
            return right ? (dashes[0], dashes[1]) : (dashes[1], dashes[0])
        }
        let bars = stem.components(separatedBy: "_").map(clean).filter { $0.count > 1 }
        guard bars.count > 1, TitleTidy.key(bars[0]) == TitleTidy.key(title),
              // One lone word is too much of a guess.
              bars[1].contains(" ") || known.has(bars[1]) else { return nil }
        return surname(bars[0]) || known.has(bars[0]) ? (bars[1], bars[0]) : (title, bars[1])
    }

    /// "Alexis DUSABE": a first name, then a family name in capitals. People are written like that, songs are not.
    private static func surname(_ s: String) -> Bool {
        let w = s.split(separator: " ")
        func loud(_ x: Substring) -> Bool { x.count > 2 && x.allSatisfy { $0.isUppercase } }
        return w.count == 2 && loud(w[1]) && !loud(w[0]) && w[0].first?.isUppercase == true
    }

    /// "AMBASSADORS OF CHRIST CHOIR" as "Ambassadors of Christ Choir".
    private static func calmName(_ s: String) -> String {
        let calm = TitleTidy.casing(s)
        return calm == s ? s : calm.replacingOccurrences(of: " Of ", with: " of ").replacingOccurrences(of: " The ", with: " the ").replacingOccurrences(of: " And ", with: " and ")
    }

    /// The last part of a title, after a dash or a comma.
    private static func tail(_ t: String) -> (String, String)? {
        for mark in [#"\s+-\s+"#, #"(?<=\S{3})-(?=[A-Z][a-z]+ [A-Z])"#, #",\s+"#] {
            var last: Range<String.Index>?, from = t.startIndex
            while let r = t.range(of: mark, options: .regularExpression, range: from..<t.endIndex) { last = r; from = r.upperBound }
            guard let last else { continue }
            let left = TitleTidy.trim(String(t[..<last.lowerBound])), right = TitleTidy.trim(String(t[last.upperBound...]))
            if !left.isEmpty, !right.isEmpty { return (left, right) }
        }
        return nil
    }

    /// Two or three words, each with a capital.
    private static func looksLikeName(_ s: String) -> Bool {
        let w = s.split(separator: " ")
        return (2...3).contains(w.count) && w.allSatisfy { $0.first?.isUppercase == true && $0.allSatisfy { $0.isLetter || $0 == "." || $0 == "'" } }
    }

    /// "The One That Got Away" is a line from a song, not somebody's name.
    private static func sentence(_ s: String) -> Bool {
        let words = s.lowercased().split(separator: " ").map(String.init)
        let small: Set<String> = ["you", "that", "me", "my", "is", "a", "like", "when", "where", "i", "it", "your", "we", "to", "for"]
        return words.count > 3 && words.contains(where: small.contains) && !words.contains("by") && !words.contains("cover")
    }

    // MARK: The same song twice

    private static func doubles(_ songs: [Song]) -> [Finding] {
        var groups: [String: [Song]] = [:]
        for s in songs where s.artist != Song.unknownArtist {
            let title = TitleTidy.key(tidyTitle(s.title).replacingOccurrences(of: guestMark, with: "", options: .regularExpression))
            if !title.isEmpty { groups[TitleTidy.key(lead(s.artist)) + "|" + title, default: []].append(s) }
        }
        return groups.values.filter { $0.count > 1 }.map { g in
            g.sorted { $0.duration > $1.duration }
        }.sorted { $0[0].title < $1[0].title }.map { g in
            Finding(kind: .double, fixes: g.map { Fix(song: $0.id, title: $0.title, artist: $0.artist) }, ready: false)
        }
    }

    // MARK: Names

    private static let guestMark = #"(?i)\s+[\(\[]?(?:ft|feat|featuring)\b\.?\s+(.+?)[\)\]]?\s*$"#

    /// "Joeboy" of "Joeboy ft. Qing Madi".
    static func lead(_ artist: String) -> String { artist.replacingOccurrences(of: guestMark, with: "", options: .regularExpression) }
    static func guests(_ s: String) -> String? {
        guard let r = s.range(of: guestMark, options: .regularExpression) else { return nil }
        let part = s[r].replacingOccurrences(of: #"(?i)^\s*[\(\[]?(?:ft|feat|featuring)\b\.?\s+"#, with: "", options: .regularExpression)
        return part.trimmingCharacters(in: CharacterSet(charactersIn: ")] "))
    }
    /// Without anything in brackets.
    private static func bare(_ s: String) -> String { TitleTidy.trim(s.replacingOccurrences(of: #"[\(\[].*$"#, with: "", options: .regularExpression)) }

    /// Every artist in the library, and how each is written.
    private struct Names {
        /// Key of a name to its spellings and how many songs use each.
        private var spelled: [String: [String: Int]] = [:]
        /// Keys that are one slip away from a name with more songs.
        private var near: [String: String] = [:]

        init(_ songs: [Song]) {
            for s in songs where s.artist != Song.unknownArtist {
                let name = Cleanup.lead(s.artist)
                spelled[TitleTidy.key(name), default: [:]][name, default: 0] += 1
            }
            let keys = spelled.keys.filter { $0.count >= 8 }.sorted()
            for a in keys {
                for b in keys where a != b && Names.oneSlip(a, b) {
                    // The one with fewer songs follows. When equal, the longer one does.
                    let (x, y) = (count(a), count(b))
                    if near[b] == nil, x < y || x == y && (a.count, a) > (b.count, b) { near[a] = b }
                }
            }
        }

        private func count(_ key: String) -> Int { spelled[key]?.values.reduce(0, +) ?? 0 }
        func home(_ name: String) -> String { let k = TitleTidy.key(Cleanup.lead(name)); return near[k] ?? k }
        func has(_ name: String) -> Bool { let k = TitleTidy.key(Cleanup.lead(name)); return k.count > 2 && spelled[k] != nil }
        /// More than one song has this artist.
        func shared(_ name: String) -> Bool { let h = home(name); return count(h) + near.filter { $0.value == h }.reduce(0) { $0 + count($1.key) } > 1 }
        func same(_ a: String, _ b: String) -> Bool { home(a) == home(b) }

        /// Best first: not all in capitals, spaces between the words, then most songs.
        func spellings(_ home: String) -> [String] {
            var all = spelled[home] ?? [:]
            for (k, h) in near where h == home { all.merge(spelled[k] ?? [:]) { $0 + $1 } }
            func loud(_ s: String) -> Bool { TitleTidy.casing(s) != s }
            let calm = all.filter { !loud($0.key) }
            let ranked = (calm.isEmpty ? all : calm).sorted {
                let (a, b) = ($0.key.filter { $0 == " " }.count, $1.key.filter { $0 == " " }.count)
                if TitleTidy.key($0.key) == TitleTidy.key($1.key), a != b { return a > b }
                return $0.value != $1.value ? $0.value > $1.value : ($0.key.count, $0.key) < ($1.key.count, $1.key)
            }
            return ranked.map(\.key)
        }
        func best(_ name: String) -> String {
            let all = spellings(home(name))
            // One artist written in capitals everywhere may be meant that way: leave it.
            return all.first ?? name
        }

        /// One letter added, left out or changed.
        private static func oneSlip(_ a: String, _ b: String) -> Bool {
            let x = Array(a), y = Array(b)
            guard abs(x.count - y.count) <= 1 else { return false }
            var i = 0
            while i < min(x.count, y.count), x[i] == y[i] { i += 1 }
            let (p, q) = (x.count >= y.count ? i + 1 : i, y.count >= x.count ? i + 1 : i)
            // Numbers are never a slip.
            guard !(i < x.count && x[i].isNumber), !(i < y.count && y[i].isNumber) else { return false }
            return Array(x.dropFirst(p)) == Array(y.dropFirst(q))
        }
    }
}
