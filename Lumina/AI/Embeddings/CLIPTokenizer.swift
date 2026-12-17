import Foundation

/// Byte-pair tokenizer compatible with OpenAI CLIP (vocab.json + merges.txt).
struct CLIPTokenizer: Sendable {
    private let vocab: [String: Int32]
    private let ranks: [String: Int]
    private let byteChars: [UInt8: Character]
    let contextLength = 77

    init(vocabURL: URL, mergesURL: URL) throws {
        vocab = try JSONDecoder().decode([String: Int32].self, from: Data(contentsOf: vocabURL))
        var r: [String: Int] = [:]
        for (i, line) in try String(contentsOf: mergesURL, encoding: .utf8).split(separator: "\n").enumerated() where !line.hasPrefix("#") {
            r[String(line)] = i
        }
        ranks = r
        var map: [UInt8: Character] = [:]
        var n = 0
        for b in 0...255 {
            let printable = (33...126).contains(b) || (161...172).contains(b) || (174...255).contains(b)
            let scalar = printable ? b : 256 + n
            if !printable { n += 1 }
            if let u = Unicode.Scalar(scalar) { map[UInt8(b)] = Character(u) }
        }
        byteChars = map
    }

    func encode(_ text: String) -> [Int32] {
        let clean = text.precomposedStringWithCanonicalMapping.lowercased()
        var ids: [Int32] = [vocab["<|startoftext|>"] ?? 49406]
        let pattern = #"'s|'t|'re|'ve|'m|'ll|'d|[\p{L}]+|[\p{N}]|[^\s\p{L}\p{N}]+"#
        if let re = try? NSRegularExpression(pattern: pattern) {
            let ns = clean as NSString
            for m in re.matches(in: clean, range: NSRange(location: 0, length: ns.length)) {
                let chars = ns.substring(with: m.range).utf8.compactMap { byteChars[$0] }
                for piece in bpe(chars) { if let id = vocab[piece] { ids.append(id) } }
            }
        }
        let end = vocab["<|endoftext|>"] ?? 49407
        ids = Array(ids.prefix(contextLength - 1)) + [end]
        return ids + [Int32](repeating: end, count: contextLength - ids.count)
    }

    private func bpe(_ chars: [Character]) -> [String] {
        guard let last = chars.last else { return [] }
        var parts = chars.dropLast().map(String.init) + [String(last) + "</w>"]
        while parts.count > 1 {
            var best: (rank: Int, index: Int)?
            for i in 0..<(parts.count - 1) {
                if let r = ranks[parts[i] + " " + parts[i + 1]], r < (best?.rank ?? .max) { best = (r, i) }
            }
            guard let b = best else { break }
            parts[b.index] += parts[b.index + 1]
            parts.remove(at: b.index + 1)
        }
        return parts
    }
}
