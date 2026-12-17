import Foundation

struct SearchQuery: Sendable, Equatable {
    var raw = ""
    /// Free text left after structured filters were extracted.
    var terms: [String] = []
    var categories: Set<PhotoCategory> = []
    var dateRange: ClosedRange<Date>?
    var location: String?
    var mediaType: MediaType?
    var favoritesOnly = false
    var textContains: String?
}

/// Deterministic natural-language query parser (English).
struct QueryParser: Sendable {
    var calendar: Calendar = .current
    var now: Date = .now

    private static let categoryWords: [String: PhotoCategory] = {
        var m: [String: PhotoCategory] = [:]
        for c in PhotoCategory.allCases where c != .night { m[c.rawValue] = c }
        let extra: [PhotoCategory: [String]] = [
            .dogs: ["dog", "puppy", "puppies"], .cats: ["cat", "kitten", "kittens"], .beaches: ["beach"],
            .mountains: ["mountain"], .sunsets: ["sunset", "sunrise"], .flowers: ["flower"], .receipts: ["receipt"],
            .screenshots: ["screenshot"], .vehicles: ["car", "cars", "vehicle"], .documents: ["document"],
            .animals: ["animal", "pet", "pets"], .night: ["night"], .people: ["person"], .food: ["meal", "meals"],
        ]
        for (c, ws) in extra { for w in ws { m[w] = c } }
        return m
    }()

    private static let stopWords: Set<String> = ["a", "an", "the", "of", "my", "me", "i", "in", "on", "at", "from", "with", "and", "during", "show", "find", "all", "photos", "photo", "pictures", "picture", "pics", "images", "image", "taken", "containing", "that", "are", "is", "best", "last", "this"]

    func parse(_ text: String) -> SearchQuery {
        var q = SearchQuery(raw: text)
        var s = " " + text.lowercased().replacingOccurrences(of: #"[^\p{L}\p{N}\s]"#, with: " ", options: .regularExpression) + " "
        func take(_ pattern: String) -> String? {
            guard let r = s.range(of: pattern, options: .regularExpression) else { return nil }
            let m = String(s[r]); s.replaceSubrange(r, with: " "); return m.trimmingCharacters(in: .whitespaces)
        }
        if let r = text.range(of: #"(?i)\bcontaining\s+(.+)$"#, options: .regularExpression) {
            let rest = text[r].dropFirst("containing".count).trimmingCharacters(in: .whitespaces)
            q.textContains = rest.trimmingCharacters(in: CharacterSet(charactersIn: "\"'“”"))
            if let cut = s.range(of: " containing ") { s = String(s[..<cut.lowerBound]) + " " }
        }
        if take(#"\b(favou?rites?|favou?rited)\b"#) != nil { q.favoritesOnly = true }
        if take(#"\b(videos?|movies?)\b"#) != nil { q.mediaType = .video }
        if take(#"\blive photos?\b"#) != nil { q.mediaType = .livePhoto }
        q.dateRange = dateRange(&s)
        if let r = text.range(of: #"\b(?:taken in|taken at|in|at|from)\s+([A-Z][\p{L}]+(?:\s+[A-Z][\p{L}]+)*)"#, options: .regularExpression) {
            var place = String(text[r])
            for p in ["taken in ", "taken at ", "in ", "at ", "from "] where place.hasPrefix(p) { place.removeFirst(p.count); break }
            let l = place.lowercased()
            if Self.months[l] == nil, !["summer", "winter", "spring", "fall", "autumn"].contains(l) {
                q.location = place
                if let lr = s.range(of: " " + l + " ") { s.replaceSubrange(lr, with: " ") }
            }
        }
        for w in s.split(separator: " ").map(String.init) {
            if let c = Self.categoryWords[w] { q.categories.insert(c) }
            else if !Self.stopWords.contains(w) { q.terms.append(w) }
        }
        return q
    }

    static let months: [String: Int] = ["january": 1, "february": 2, "march": 3, "april": 4, "may": 5, "june": 6, "july": 7, "august": 8, "september": 9, "october": 10, "november": 11, "december": 12]
    private static let numbers = ["one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "twelve": 12]

    private func interval(_ start: DateComponents, _ length: DateComponents) -> ClosedRange<Date>? {
        guard let a = calendar.date(from: start), let b = calendar.date(byAdding: length, to: a) else { return nil }
        return a...b.addingTimeInterval(-1)
    }

    private func dateRange(_ s: inout String) -> ClosedRange<Date>? {
        func take(_ pattern: String) -> String? {
            guard let r = s.range(of: pattern, options: .regularExpression) else { return nil }
            let m = String(s[r]); s.replaceSubrange(r, with: " "); return m.trimmingCharacters(in: .whitespaces)
        }
        let today = calendar.startOfDay(for: now)
        let y = calendar.component(.year, from: now), mo = calendar.component(.month, from: now)
        func back(_ c: DateComponents) -> ClosedRange<Date>? { calendar.date(byAdding: c, to: today).map { $0...now } }
        if let m = take(#"\b(last|past) (\d+|one|two|three|four|five|six|twelve) (days?|weeks?|months?|years?)\b"#) {
            let p = m.split(separator: " ").map(String.init)
            let n = Int(p[1]) ?? Self.numbers[p[1]] ?? 1
            guard n <= 10_000 else { return nil }
            if p[2].hasPrefix("day") { return back(DateComponents(day: -n)) }
            if p[2].hasPrefix("week") { return back(DateComponents(day: -7 * n)) }
            if p[2].hasPrefix("month") { return back(DateComponents(month: -n)) }
            return back(DateComponents(year: -n))
        }
        if take(#"\btoday\b"#) != nil { return today...now }
        if take(#"\byesterday\b"#) != nil { return interval(calendar.dateComponents([.year, .month, .day], from: today.addingTimeInterval(-43_200)), DateComponents(day: 1)) }
        if take(#"\blast week\b"#) != nil { return back(DateComponents(day: -7)) }
        if take(#"\blast month\b"#) != nil { return interval(DateComponents(year: y, month: mo - 1, day: 1), DateComponents(month: 1)) }
        if take(#"\bthis month\b"#) != nil { return interval(DateComponents(year: y, month: mo, day: 1), DateComponents(month: 1)) }
        if take(#"\blast year\b"#) != nil { return interval(DateComponents(year: y - 1, month: 1, day: 1), DateComponents(year: 1)) }
        if take(#"\bthis year\b"#) != nil { return interval(DateComponents(year: y, month: 1, day: 1), DateComponents(year: 1)) }
        // Northern-hemisphere meteorological seasons.
        let seasons = ["spring": 3, "summer": 6, "fall": 9, "autumn": 9, "winter": 12]
        if let m = take(#"\b(last )?(spring|summer|fall|autumn|winter)( (19|20)\d\d)?\b"#) {
            let p = m.split(separator: " ").map(String.init)
            if let name = p.first(where: { seasons[$0] != nil }), let start = seasons[name] {
                let year = p.compactMap { Int($0) }.first ?? (p.first == "last" || mo < start ? y - 1 : y)
                return interval(DateComponents(year: year, month: start, day: 1), DateComponents(month: 3))
            }
        }
        for (name, num) in Self.months {
            let pattern = name == "may" ? #"\b(in|from) may( (19|20)\d\d)?\b"# : #"\b"# + name + #"( (19|20)\d\d)?\b"#
            if let m = take(pattern) {
                let year = m.split(separator: " ").compactMap { Int($0) }.first ?? (num > mo ? y - 1 : y)
                return interval(DateComponents(year: year, month: num, day: 1), DateComponents(month: 1))
            }
        }
        if let m = take(#"\b(19|20)\d\d\b"#), let year = Int(m) { return interval(DateComponents(year: year, month: 1, day: 1), DateComponents(year: 1)) }
        return nil
    }
}
