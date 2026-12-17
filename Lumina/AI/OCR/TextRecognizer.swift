import Foundation
import Vision
import NaturalLanguage
import CoreGraphics

enum TextRecognizer {
    static func recognize(_ image: CGImage) async throws -> (text: String, language: String?, confidence: Double) {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.automaticallyDetectsLanguage = true
        let obs = try await request.perform(on: image)
        let lines = obs.compactMap { $0.topCandidates(1).first }
        let text = lines.map(\.string).joined(separator: "\n")
        let conf = lines.isEmpty ? 0 : Double(lines.map(\.confidence).reduce(0, +)) / Double(lines.count)
        return (text, text.isEmpty ? nil : NLLanguageRecognizer.dominantLanguage(for: text)?.rawValue, conf)
    }
}

enum DocumentKind: String, CaseIterable, Sendable, Identifiable {
    case receipt = "Receipts", businessCard = "Business cards", menu = "Menus", notes = "Notes & documents"
    var id: String { rawValue }
}

struct TextEntities: Sendable, Equatable {
    var urls: [String] = [], emails: [String] = [], phones: [String] = [], dates: [String] = []

    static func detect(in text: String) -> TextEntities {
        var out = TextEntities()
        let types: NSTextCheckingResult.CheckingType = [.link, .phoneNumber, .date]
        guard let d = try? NSDataDetector(types: types.rawValue) else { return out }
        let ns = text as NSString
        for m in d.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let s = ns.substring(with: m.range)
            switch m.resultType {
            case .link where m.url?.scheme == "mailto": out.emails.append(s)
            case .link: out.urls.append(s)
            case .phoneNumber: out.phones.append(s)
            case .date: out.dates.append(s)
            default: break
            }
        }
        return out
    }
}

enum DocumentClassifier {
    static func classify(_ text: String) -> DocumentKind? {
        let t = text.lowercased()
        guard t.count >= 20 else { return nil }
        func hits(_ words: [String]) -> Int { words.filter(t.contains).count }
        let hasPrice = t.range(of: #"\d+[.,]\d{2}"#, options: .regularExpression) != nil
        if hasPrice, hits(["receipt", "total", "subtotal", "tax", "invoice", "change due", "amount"]) >= 2 { return .receipt }
        if hasPrice, hits(["menu", "appetizer", "starters", "desserts", "entrée", "mains", "drinks"]) >= 2 { return .menu }
        let e = TextEntities.detect(in: text)
        if t.count < 400, !e.emails.isEmpty, !e.phones.isEmpty { return .businessCard }
        return t.count > 120 ? .notes : nil
    }
}
