import Foundation

/// The one thing the app needs from the network for small requests: send a request,
/// get back the bytes and the status. Tests replace it with a fake that never
/// touches the internet.
protocol HTTPClient: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

/// Downloads a big file straight to disk, so it never has to sit fully in memory.
protocol FileDownloading: Sendable {
    func fetchFile(from url: URL, to destination: URL) async throws
}

extension URLSession: HTTPClient {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        return (data, http)
    }
}

extension URLSession: FileDownloading {
    func fetchFile(from url: URL, to destination: URL) async throws {
        let (temporary, response) = try await download(from: url)
        let fileManager = FileManager.default
        guard let http = response as? HTTPURLResponse else {
            try? fileManager.removeItem(at: temporary)
            throw URLError(.badServerResponse)
        }
        guard (200..<300).contains(http.statusCode) else {
            try? fileManager.removeItem(at: temporary)
            throw WallpaperError.server(status: http.statusCode)
        }
        try fileManager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fileManager.removeItem(at: destination)
        try fileManager.moveItem(at: temporary, to: destination)
    }
}
