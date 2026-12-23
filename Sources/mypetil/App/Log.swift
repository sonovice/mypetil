import OSLog

/// Unified logging: `log stream --predicate 'subsystem == "com.sonovice.mypetil"'`.
enum Log {
    static let subsystem = "com.sonovice.mypetil"
    static let app = Logger(subsystem: subsystem, category: "app")
    static let windows = Logger(subsystem: subsystem, category: "windows")
    static let input = Logger(subsystem: subsystem, category: "input")
}
