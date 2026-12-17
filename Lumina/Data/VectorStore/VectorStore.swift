import Foundation
import Accelerate

/// Persistent store of fixed-width, L2-normalized vectors with a two-stage search:
/// a 1-bit-per-dimension Hamming prefilter (large stores only) and an exact cosine rerank via BLAS.
actor VectorStore {
    private(set) var dimensions = 0
    private var ids: [String] = []
    private var rowOf: [String: Int] = [:]
    private var matrix: [Float] = []
    private var signatures: [UInt64] = []
    private let url: URL?
    private let box: SecureBox?
    private var dirty = false

    /// Above this many vectors the Hamming prefilter is used.
    var exactSearchLimit: Int

    init(url: URL?, box: SecureBox? = nil, exactSearchLimit: Int = 20_000) {
        self.url = url; self.box = box; self.exactSearchLimit = exactSearchLimit
        if let url, var data = try? Data(contentsOf: url) {
            if let box { guard let plain = try? box.open(data) else { return }; data = plain }
            if let p = try? PropertyListDecoder().decode(Snapshot.self, from: data),
               p.matrix.count == p.ids.count * p.dimensions * 4 {
                dimensions = p.dimensions; ids = p.ids
                matrix = p.matrix.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
                for (i, id) in ids.enumerated() {
                    rowOf[id] = i
                    signatures.append(contentsOf: Self.signature(matrix[i * dimensions ..< (i + 1) * dimensions]))
                }
            }
        }
    }

    private struct Snapshot: Codable { var dimensions: Int; var ids: [String]; var matrix: Data }

    var count: Int { ids.count }
    func allIDs() -> [String] { ids }
    func vector(for id: String) -> [Float]? {
        rowOf[id].map { Array(matrix[$0 * dimensions ..< ($0 + 1) * dimensions]) }
    }

    static func normalized(_ v: [Float]) -> [Float] {
        let n = sqrt(vDSP.sumOfSquares(v))
        return n > 0 ? vDSP.divide(v, n) : v
    }

    static func cosine(_ a: [Float], _ b: [Float]) -> Float {
        guard a.count == b.count, !a.isEmpty else { return 0 }
        let d = sqrt(vDSP.sumOfSquares(a)) * sqrt(vDSP.sumOfSquares(b))
        return d > 0 ? vDSP.dot(a, b) / d : 0
    }

    private static func signature(_ v: ArraySlice<Float>) -> [UInt64] {
        var words = [UInt64](repeating: 0, count: (v.count + 63) / 64)
        for (i, x) in v.enumerated() where x > 0 { words[i / 64] |= 1 << UInt64(i % 64) }
        return words
    }

    func upsert(id: String, vector raw: [Float]) throws {
        guard !raw.isEmpty, raw.allSatisfy(\.isFinite) else { throw LuminaError.modelInvalid("model produced an invalid vector") }
        if dimensions == 0 || ids.isEmpty { dimensions = raw.count }
        guard raw.count == dimensions else { throw LuminaError.modelInvalid("expected \(dimensions) dimensions, got \(raw.count)") }
        let v = Self.normalized(raw)
        let sig = Self.signature(v[...]), words = sig.count
        if let row = rowOf[id] {
            matrix.replaceSubrange(row * dimensions ..< (row + 1) * dimensions, with: v)
            signatures.replaceSubrange(row * words ..< (row + 1) * words, with: sig)
        } else {
            rowOf[id] = ids.count
            ids.append(id); matrix.append(contentsOf: v); signatures.append(contentsOf: sig)
        }
        dirty = true
    }

    func remove(ids removed: [String]) {
        let words = (dimensions + 63) / 64
        // A video can own several vectors, stored as "id", "id#1", "id#2"...
        let owners = Set(removed)
        let frames = ids.filter { key in key.lastIndex(of: "#").map { owners.contains(String(key[..<$0])) } ?? false }
        for id in removed + frames {
            guard let row = rowOf.removeValue(forKey: id) else { continue }
            let last = ids.count - 1
            if row != last {
                ids[row] = ids[last]; rowOf[ids[row]] = row
                matrix.replaceSubrange(row * dimensions ..< (row + 1) * dimensions, with: Array(matrix[last * dimensions ..< (last + 1) * dimensions]))
                signatures.replaceSubrange(row * words ..< (row + 1) * words, with: Array(signatures[last * words ..< (last + 1) * words]))
            }
            ids.removeLast(); matrix.removeLast(dimensions); signatures.removeLast(words)
            dirty = true
        }
    }

    func search(_ rawQuery: [Float], k: Int) -> [(id: String, score: Float)] {
        guard rawQuery.count == dimensions, !ids.isEmpty else { return [] }
        let q = Self.normalized(rawQuery)
        var rows = Array(0..<ids.count)
        var scores: [Float]
        if ids.count > exactSearchLimit {
            let qs = Self.signature(q[...]), words = qs.count
            let keep = max(k * 20, 4_000)
            var histogram = [Int](repeating: 0, count: dimensions + 1)
            var dist = [Int](repeating: 0, count: ids.count)
            signatures.withUnsafeBufferPointer { s in
                for r in 0..<ids.count {
                    var d = 0
                    for w in 0..<words { d += (s[r * words + w] ^ qs[w]).nonzeroBitCount }
                    dist[r] = d; histogram[d] += 1
                }
            }
            var cutoff = 0, total = 0
            while cutoff < dimensions, total + histogram[cutoff] < keep { total += histogram[cutoff]; cutoff += 1 }
            rows = rows.filter { dist[$0] <= cutoff }
            scores = rows.map { r in
                matrix.withUnsafeBufferPointer { m in
                    var out: Float = 0
                    if let base = m.baseAddress { vDSP_dotpr(base + r * dimensions, 1, q, 1, &out, vDSP_Length(dimensions)) }
                    return out
                }
            }
        } else {
            scores = [Float](repeating: 0, count: ids.count)
            vDSP_mmul(matrix, 1, q, 1, &scores, 1, vDSP_Length(ids.count), 1, vDSP_Length(dimensions))
        }
        return zip(rows, scores).sorted { $0.1 > $1.1 }.prefix(k).map { (ids[$0.0], $0.1) }
    }

    func flush() throws {
        guard dirty, let url else { return }
        let snap = Snapshot(dimensions: dimensions, ids: ids, matrix: matrix.withUnsafeBufferPointer { Data(buffer: $0) })
        let enc = PropertyListEncoder(); enc.outputFormat = .binary
        var data = try enc.encode(snap)
        if let box { data = try box.seal(data) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: url, options: .atomic)
        #endif
        dirty = false
    }

    func clear() {
        ids = []; rowOf = [:]; matrix = []; signatures = []; dimensions = 0; dirty = false
        if let url { try? FileManager.default.removeItem(at: url) }
    }
}
