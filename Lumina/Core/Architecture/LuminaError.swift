import Foundation

enum LuminaError: LocalizedError, Equatable, Sendable {
    case permissionDenied
    case assetMissing
    case iCloudOnly
    case imageDecodeFailed
    case modelUnavailable(String)
    case modelInvalid(String)
    case insufficientStorage
    case deletionCancelled
    case exportFailed(String)
    case keychain(Int32)
    case database(String)
    case unsupported(String)

    var errorDescription: String? {
        switch self {
        case .permissionDenied: "Lumina doesn't have access to your photos."
        case .assetMissing: "This item is no longer in your photo library."
        case .iCloudOnly: "This item is stored in iCloud and isn't downloaded on this device."
        case .imageDecodeFailed: "This image couldn't be read. The file may be damaged."
        case .modelUnavailable(let m): "\(m) isn't installed."
        case .modelInvalid(let m): "That model can't be used: \(m)"
        case .insufficientStorage: "There isn't enough free space to finish this."
        case .deletionCancelled: "Nothing was deleted."
        case .exportFailed(let m): "Export failed: \(m)"
        case .keychain(let s): "Secure storage is unavailable (Keychain error \(s))."
        case .database(let m): "Lumina's database has a problem: \(m)"
        case .unsupported(let m): m
        }
    }
}
