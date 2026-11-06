import Foundation

/// The SwiftData store lives in the app's own Application Support: an app suspended while
/// holding SQLite locks in the App Group container is killed (0xdead10cc).
nonisolated enum ModelStoreLocation {
    private static let name = "default.store"
    private static let sidecars = ["default.store-wal", "default.store-shm", ".default_SUPPORT", "default_ckAssets"]

    /// Moves the store out of the App Group if it is still there and returns the URL to open.
    static func storeURL() -> URL {
        let directory = URL.applicationSupportDirectory
        let destination = directory.appending(path: name)
        guard let group = AppGroup.containerURL else { return destination }
        let oldDirectory = group.appending(path: "Library/Application Support")
        let old = oldDirectory.appending(path: name)
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: old.path),
              !fileManager.fileExists(atPath: destination.path) else { return destination }
        do {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            return old
        }
        for item in sidecars {
            let source = oldDirectory.appending(path: item)
            guard fileManager.fileExists(atPath: source.path) else { continue }
            let target = directory.appending(path: item)
            try? fileManager.removeItem(at: target)
            try? fileManager.moveItem(at: source, to: target)
        }
        do {
            try fileManager.moveItem(at: old, to: destination)
            return destination
        } catch {
            return old
        }
    }
}
