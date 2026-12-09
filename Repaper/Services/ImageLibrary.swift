import Foundation
import ImageIO

/// Looks after the full-size wallpaper files on disk.
///
/// It uses three folders:
/// - `cacheDirectory`: every full-size file that was downloaded. Safe to delete at any time.
/// - `desktopDirectory`: the files macOS is showing as the desktop. macOS only remembers the
///   file's location, so these must not disappear the way cache files can.
/// - `downloadsDirectory`: where the Download button puts a copy for the user to keep.
struct ImageLibrary: Sendable {
    let cacheDirectory: URL
    let desktopDirectory: URL
    let downloadsDirectory: URL
    let downloader: any FileDownloading

    /// Returns the full-size file for a wallpaper, downloading it only if it is not cached yet.
    func fullImage(for wallpaper: Wallpaper) async throws -> URL {
        let fileManager = FileManager.default
        let file = cacheDirectory.appending(path: wallpaper.fileName)
        if fileManager.fileExists(atPath: file.path) {
            return file
        }

        // Download under a temporary name first. A half-finished download can then
        // never be mistaken for a complete file.
        let partial = cacheDirectory.appending(path: wallpaper.fileName + ".part")
        try fileManager.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        do {
            try await downloader.fetchFile(from: wallpaper.fullURL, to: partial)
            guard Self.isImage(partial) else { throw WallpaperError.notAnImage }
            try? fileManager.removeItem(at: file)
            try fileManager.moveItem(at: partial, to: file)
        } catch {
            try? fileManager.removeItem(at: partial)
            throw error
        }
        return file
    }

    /// Copies a cached file into the folder for desktop pictures and returns the copy.
    func installForDesktop(_ cached: URL) throws -> URL {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: desktopDirectory, withIntermediateDirectories: true)
        let destination = desktopDirectory.appending(path: cached.lastPathComponent)
        if !fileManager.fileExists(atPath: destination.path) {
            try fileManager.copyItem(at: cached, to: destination)
        }
        // Mark it as the newest one, so `trimDesktopFiles` keeps it.
        try? fileManager.setAttributes([.modificationDate: Date()], ofItemAtPath: destination.path)
        return destination
    }

    /// Deletes old desktop pictures, keeping the newest few. A few are kept, not just one,
    /// because other Spaces (virtual desktops) may still be showing an older file.
    func trimDesktopFiles(keeping count: Int = 5) {
        for file in Self.filesNewestFirst(in: desktopDirectory).dropFirst(count) {
            try? FileManager.default.removeItem(at: file.url)
        }
    }

    /// Puts a copy of a cached file in the Downloads folder and returns where it went.
    func saveCopy(of cached: URL) throws -> URL {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: downloadsDirectory, withIntermediateDirectories: true)

        let name = cached.deletingPathExtension().lastPathComponent
        let fileExtension = cached.pathExtension
        let size = Self.size(of: cached)

        var candidate = downloadsDirectory.appending(path: cached.lastPathComponent)
        var number = 2
        while fileManager.fileExists(atPath: candidate.path) {
            // Same name and same size: this wallpaper was saved before. Reuse that file.
            if Self.size(of: candidate) == size {
                return candidate
            }
            candidate = downloadsDirectory.appending(path: "\(name) \(number).\(fileExtension)")
            number += 1
        }
        try fileManager.copyItem(at: cached, to: candidate)
        return candidate
    }

    /// Deletes the oldest cached files until the cache is under the size limit.
    func pruneCache(limitInBytes: Int) {
        var total = 0
        for file in Self.filesNewestFirst(in: cacheDirectory) {
            total += file.size
            if total > limitInBytes {
                try? FileManager.default.removeItem(at: file.url)
            }
        }
    }

    // MARK: - Helpers

    static func isImage(_ file: URL) -> Bool {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return false }
        return CGImageSourceGetCount(source) > 0
    }

    private static func size(of file: URL) -> Int {
        (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    }

    private static func filesNewestFirst(in directory: URL) -> [(url: URL, size: Int)] {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys))) ?? []
        return files
            .compactMap { url -> (url: URL, size: Int, date: Date)? in
                guard let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true else { return nil }
                return (url, values.fileSize ?? 0, values.contentModificationDate ?? .distantPast)
            }
            .sorted { $0.date > $1.date }
            .map { (url: $0.url, size: $0.size) }
    }
}
