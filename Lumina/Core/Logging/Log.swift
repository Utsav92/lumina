import OSLog

/// Loggers never receive recognized text, file names, or coordinates.
enum Log {
    static let subsystem = "app.lumina.photos"
    static let app = Logger(subsystem: subsystem, category: "app")
    static let index = Logger(subsystem: subsystem, category: "indexing")
    static let photos = Logger(subsystem: subsystem, category: "photokit")
    static let search = Logger(subsystem: subsystem, category: "search")
    static let signposter = OSSignposter(subsystem: subsystem, category: .pointsOfInterest)
}
