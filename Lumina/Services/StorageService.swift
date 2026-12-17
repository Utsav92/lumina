import Foundation

enum StorageService {
    static func size(of url: URL) -> Int64 {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return 0 }
        if !isDir.boolValue { return Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        var total: Int64 = 0
        if let e = fm.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) {
            for case let f as URL in e { total += Int64((try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        }
        return total
    }

    static func databaseBytes(root: URL) -> Int64 {
        ["lumina.store", "lumina.store-wal", "lumina.store-shm", "feature-prints.bin", "embeddings.bin", "faces.bin"]
            .reduce(0) { $0 + size(of: root.appending(path: $1)) }
    }
}
