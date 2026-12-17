import Foundation
import CoreLocation
import CryptoKit

enum DuplicateKind: String, Codable, Sendable, CaseIterable {
    case exact, similar, moment
    var title: String {
        switch self {
        case .exact: "Exact duplicates"
        case .similar: "Visually similar"
        case .moment: "Similar moments"
        }
    }
}

struct DuplicateSet: Identifiable, Sendable, Hashable {
    struct Member: Identifiable, Sendable, Hashable { let id: String; let similarity: Double }
    let kind: DuplicateKind
    var members: [Member]
    var recommendedID: String
    var savings: Int64
    var signature: String { Self.signature(kind: kind, ids: members.map(\.id)) }
    var id: String { signature }

    static func signature(kind: DuplicateKind, ids: [String]) -> String {
        let s = kind.rawValue + "|" + ids.sorted().joined(separator: "|")
        return SHA256.hash(data: Data(s.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }
}

struct UnionFind {
    private var parent: [Int]
    init(count: Int) { parent = Array(0..<count) }
    mutating func find(_ i: Int) -> Int {
        var i = i
        while parent[i] != i { parent[i] = parent[parent[i]]; i = parent[i] }
        return i
    }
    mutating func union(_ a: Int, _ b: Int) { let x = find(a), y = find(b); if x != y { parent[x] = y } }
}

enum DuplicateEngine {
    /// Level 1 preliminary filter: only assets sharing type, dimensions and duration get hashed.
    static func exactCandidates(_ photos: [IndexedPhoto]) -> [[String]] {
        struct Key: Hashable { let w: Int; let h: Int; let t: MediaType; let d: Int }
        return Dictionary(grouping: photos) { Key(w: $0.asset.width, h: $0.asset.height, t: $0.asset.mediaType, d: Int($0.asset.duration * 10)) }
            .values.filter { $0.count > 1 }.map { $0.map(\.id) }
    }

    /// Candidate pairs within `maxDistance` Hamming bits, found by multi-index hashing:
    /// split 64 bits into maxDistance+1 bands; by pigeonhole a true match shares a band exactly.
    static func hashCandidatePairs(_ hashes: [UInt64], maxDistance: Int, maxBucket: Int = 512) -> [(Int, Int)] {
        let bands = maxDistance + 1
        var seen = Set<UInt64>()
        var out: [(Int, Int)] = []
        for b in 0..<bands {
            let lo = b * 64 / bands, hi = (b + 1) * 64 / bands
            let mask: UInt64 = (hi - lo == 64) ? ~0 : ((1 << UInt64(hi - lo)) - 1)
            var buckets: [UInt64: [Int]] = [:]
            for (i, h) in hashes.enumerated() { buckets[(h >> UInt64(lo)) & mask, default: []].append(i) }
            for bucket in buckets.values where bucket.count > 1 && bucket.count <= maxBucket {
                for x in 0..<(bucket.count - 1) {
                    for y in (x + 1)..<bucket.count {
                        let i = bucket[x], j = bucket[y]
                        guard PerceptualHash.distance(hashes[i], hashes[j]) <= maxDistance else { continue }
                        if seen.insert(UInt64(i) << 32 | UInt64(j)).inserted { out.append((i, j)) }
                    }
                }
            }
        }
        return out
    }

    static func recommended(_ photos: [IndexedPhoto]) -> IndexedPhoto? {
        photos.max { a, b in
            let ka = (a.asset.isFavorite ? 1 : 0, a.qualityScore ?? 0, a.asset.pixelCount, -a.asset.creationDate.timeIntervalSince1970)
            let kb = (b.asset.isFavorite ? 1 : 0, b.qualityScore ?? 0, b.asset.pixelCount, -b.asset.creationDate.timeIntervalSince1970)
            return ka < kb
        }
    }

    static func makeSet(_ kind: DuplicateKind, _ photos: [IndexedPhoto], similarity: (IndexedPhoto, IndexedPhoto) -> Double) -> DuplicateSet? {
        guard photos.count > 1, let best = recommended(photos) else { return nil }
        let members = photos.map { DuplicateSet.Member(id: $0.id, similarity: $0.id == best.id ? 1 : similarity(best, $0)) }
        let savings = photos.filter { $0.id != best.id }.reduce(Int64(0)) { $0 + $1.bytes }
        return DuplicateSet(kind: kind, members: members, recommendedID: best.id, savings: savings)
    }

    static func exactSets(_ photos: [IndexedPhoto]) -> [DuplicateSet] {
        Dictionary(grouping: photos.filter { $0.contentHash != nil }) { $0.contentHash ?? "" }
            .values.compactMap { makeSet(.exact, $0) { _, _ in 1 } }
    }

    /// Level 2: pHash + dHash agreement, confirmed by Vision feature-print distance when both prints exist.
    static func similarSets(_ photos: [IndexedPhoto], prints: [String: [Float]], maxDistance: Int = 10, maxPrintDistance: Double = 0.55) -> [DuplicateSet] {
        let usable = photos.filter { $0.perceptualHash != nil && $0.differenceHash != nil && $0.asset.mediaType != .video }
        var uf = UnionFind(count: usable.count)
        for (i, j) in hashCandidatePairs(usable.map { $0.perceptualHash ?? 0 }, maxDistance: maxDistance) {
            let a = usable[i], b = usable[j]
            guard PerceptualHash.distance(a.differenceHash ?? 0, b.differenceHash ?? 0) <= maxDistance + 2 else { continue }
            if let pa = prints[a.id], let pb = prints[b.id], euclidean(pa, pb) > maxPrintDistance { continue }
            uf.union(i, j)
        }
        var groups: [Int: [IndexedPhoto]] = [:]
        for i in usable.indices { groups[uf.find(i), default: []].append(usable[i]) }
        return groups.values.compactMap { g in
            makeSet(.similar, g) { a, b in 1 - Double(PerceptualHash.distance(a.perceptualHash ?? 0, b.perceptualHash ?? 0)) / 64 }
        }
    }

    /// Level 3: same burst, or taken within `window` seconds and `radius` meters and looking alike.
    static func momentSets(_ photos: [IndexedPhoto], window: TimeInterval = 15, radius: Double = 100, maxHashDistance: Int = 22) -> [DuplicateSet] {
        let sorted = photos.filter { $0.asset.mediaType != .video && !$0.asset.isScreenshot }.sorted { $0.asset.creationDate < $1.asset.creationDate }
        var uf = UnionFind(count: sorted.count)
        var bursts: [String: Int] = [:]
        for (i, p) in sorted.enumerated() {
            if let b = p.asset.burstID { if let j = bursts[b] { uf.union(i, j) } else { bursts[b] = i } }
            var j = i - 1
            while j >= 0, p.asset.creationDate.timeIntervalSince(sorted[j].asset.creationDate) <= window {
                let q = sorted[j]
                if let ha = p.perceptualHash, let hb = q.perceptualHash, PerceptualHash.distance(ha, hb) <= maxHashDistance, near(p.asset, q.asset, radius) { uf.union(i, j) }
                j -= 1
            }
        }
        var groups: [Int: [IndexedPhoto]] = [:]
        for i in sorted.indices { groups[uf.find(i), default: []].append(sorted[i]) }
        return groups.values.compactMap { g in
            makeSet(.moment, g) { a, b in
                guard let x = a.perceptualHash, let y = b.perceptualHash else { return 0.5 }
                return 1 - Double(PerceptualHash.distance(x, y)) / 64
            }
        }
    }

    static func near(_ a: AssetInfo, _ b: AssetInfo, _ radius: Double) -> Bool {
        guard let x = a.coordinate, let y = b.coordinate else { return true }
        return CLLocation(latitude: x.latitude, longitude: x.longitude).distance(from: CLLocation(latitude: y.latitude, longitude: y.longitude)) <= radius
    }

    static func euclidean(_ a: [Float], _ b: [Float]) -> Double {
        guard a.count == b.count else { return .infinity }
        var s: Float = 0
        for i in a.indices { let d = a[i] - b[i]; s += d * d }
        return Double(s.squareRoot())
    }
}
