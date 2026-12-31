import Foundation

protocol RelayStorage {
    func load(scope: String) throws -> Data?
    func save(scope: String, data: Data) throws
}

/// Application Support, atomic replacement, excluded from backups; never Keychain or device IDs.
struct FileStorage: RelayStorage {
    private func directory() throws -> URL {
        let base = try FileManager.default.url(for: .applicationSupportDirectory,
                                               in: .userDomainMask, appropriateFor: nil, create: true)
        var directory = base.appendingPathComponent("RelayTrack", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var resources = URLResourceValues()
        resources.isExcludedFromBackup = true
        try directory.setResourceValues(resources)
        return directory
    }
    func load(scope: String) throws -> Data? {
        let url = try directory().appendingPathComponent(scope + ".json")
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let data = try file.read(upToCount: 32769) ?? Data()
        guard data.count <= 32768 else { throw RelayError.corruptState }
        return data
    }
    func save(scope: String, data: Data) throws {
        guard data.count <= 32768 else { throw RelayError.storage }
        let url = try directory().appendingPathComponent(scope + ".json")
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: url, options: .atomic)
        #endif
    }
}
