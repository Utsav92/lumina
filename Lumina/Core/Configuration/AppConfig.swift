import Foundation

struct AppConfig: Sendable {
    var isDemo: Bool
    var isUITesting: Bool
    var isUnitTesting: Bool
    var rootDirectory: URL

    static let current: AppConfig = {
        let args = ProcessInfo.processInfo.arguments
        let unit = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        let ui = args.contains("-LuminaUITest")
        let demo = args.contains("-LuminaDemo") || ui || unit
        let base = URL.applicationSupportDirectory
        // Demo data lives in its own directory and never touches the production store.
        return AppConfig(isDemo: demo, isUITesting: ui, isUnitTesting: unit,
                         rootDirectory: base.appending(path: demo ? "LuminaDemo" : "Lumina", directoryHint: .isDirectory))
    }()

    /// Bump when analysis output changes so existing records are reprocessed.
    static let pipelineVersion = "vision-2026.1"
}
