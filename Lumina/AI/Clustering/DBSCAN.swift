import Foundation

enum DBSCAN {
    /// Returns a cluster index per point, or nil for noise.
    static func cluster(count: Int, minPoints: Int, neighbors: (Int) -> [Int]) -> [Int?] {
        var labels = [Int?](repeating: nil, count: count)
        var visited = [Bool](repeating: false, count: count)
        var next = 0
        for p in 0..<count where !visited[p] {
            visited[p] = true
            let n = neighbors(p)
            guard n.count + 1 >= minPoints else { continue }
            labels[p] = next
            var queue = n, i = 0
            while i < queue.count {
                let q = queue[i]; i += 1
                if labels[q] == nil { labels[q] = next }
                guard !visited[q] else { continue }
                visited[q] = true
                let qn = neighbors(q)
                if qn.count + 1 >= minPoints { queue.append(contentsOf: qn) }
            }
            next += 1
        }
        return labels
    }

    static func cluster(vectors: [[Float]], minSimilarity: Float, minPoints: Int) -> [Int?] {
        cluster(count: vectors.count, minPoints: minPoints) { i in
            vectors.indices.filter { $0 != i && VectorStore.cosine(vectors[i], vectors[$0]) >= minSimilarity }
        }
    }
}
