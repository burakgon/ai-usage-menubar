import Foundation

/// Where the shared reading lives. Its folder holds nothing else, so other
/// apps can watch the folder without hearing about AI Usage's own files.
protocol UsageShareFileStoring: Sendable {
    var url: URL { get }
    func write(_ text: String) throws
    func remove() throws
}

struct UsageShareFile: UsageShareFileStoring {
    /// `~/Library/Application Support/AI Usage/Shared/usage.json`
    static var defaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support", isDirectory: true)
            .appendingPathComponent("AI Usage", isDirectory: true)
            .appendingPathComponent("Shared", isDirectory: true)
            .appendingPathComponent("usage.json", isDirectory: false)
    }

    let url: URL

    init(url: URL = Self.defaultURL) {
        self.url = url
    }

    /// Replaces the file in one step, readable only by this user.
    func write(_ text: String) throws {
        try LocalTextFileAccessor().writeText(url.path, text)
    }

    func remove() throws {
        do {
            try FileManager.default.removeItem(at: url)
        } catch CocoaError.fileNoSuchFile {
            return
        }
    }
}
