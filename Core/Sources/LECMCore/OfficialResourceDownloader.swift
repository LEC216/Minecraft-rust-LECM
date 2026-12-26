import CryptoKit
import Foundation

/// Downloads publisher-verified inputs, preferring BMCLAPI. Does not assemble Horizon resources.
public struct OfficialResourceDownloader {
    public enum Failure: LocalizedError {
        case unavailableVersion, unexpectedMetadata, unsupportedSource, httpStatus(Int)
        case invalidLength, checksumMismatch

        public var errorDescription: String? {
            switch self {
            case .unavailableVersion: return "官方清单中找不到目标版本。"
            case .unexpectedMetadata: return "官方资源清单格式不符，已停止。"
            case .unsupportedSource: return "下载地址不在允许的官方源或镜像内。"
            case .httpStatus(let status): return "下载失败（HTTP \(status)）。"
            case .invalidLength: return "文件大小与清单不符，已停止。"
            case .checksumMismatch: return "文件校验失败，未保存该文件。"
            }
        }
    }

    public struct Progress: Sendable {
        public let verifiedFiles: Int
        public let totalFiles: Int
    }

    private struct File: Decodable, Sendable {
        let url: URL
        let sha1: String
        let size: Int64
    }
    private struct VersionFiles: Decodable {
        let id: String
        let downloads: [String: File]
        let assetIndex: File
    }
    private struct ObjectIndex: Decodable { let objects: [String: AssetObject] }
    private struct AssetObject: Decodable { let hash: String; let size: Int64 }
    private struct Download: Sendable {
        let file: File
        let destination: URL
    }

    // Use a separate session without account cookies, keychain credentials or URL caching.
    private final class ResourceRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        func urlSession(
            _ session: URLSession, task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            let originalURL = task.originalRequest?.url
            let mirrored = originalURL.map(OfficialResourceDownloader.isMirrorEntry) == true
            let allowed = request.url.map { OfficialResourceDownloader.isAllowed($0, mirrored: mirrored) } == true
            completionHandler(allowed ? request : nil)
        }
    }

    private actor MirrorHealth {
        private var consecutiveFailures = 0
        private var disabled = false

        func canTry() -> Bool { !disabled }
        func succeeded() { consecutiveFailures = 0 }
        func failed() {
            consecutiveFailures += 1
            if consecutiveFailures >= 4 { disabled = true }
        }
    }

    #if os(iOS)
    private let configuration: URLSessionConfiguration
    #else
    private let session: URLSession
    #endif
    private let mirrorHealth = MirrorHealth()
    private static let mirrorHost = "bmclapi2.bangbang93.com"

    // Pin known Mojang 26.3 metadata so a mirror cannot substitute its own
    // version metadata and accompanying file checksums.
    private static let versionURL = URL(string: "https://piston-meta.mojang.com/v1/packages/8a56e718e635b6285e362744be29149f3402cc6c/26.3.json")!
    private static let versionSHA1 = "8a56e718e635b6285e362744be29149f3402cc6c"
    private static let versionSHA256 = "3d134ee4b2fcf6d85eb5703c1c896774cc3d5f8ee8df42f9597911f1d32aeaf4"
    private static let maximumMetadata = Int64(16 * 1024 * 1024)
    private static let maximumFile = Int64(512 * 1024 * 1024)
    private static let officialHosts: Set<String> = [
        "piston-meta.mojang.com", "piston-data.mojang.com", "launcher.mojang.com",
        "launchermeta.mojang.com", "resources.download.minecraft.net"
    ]

    public init() {
        #if os(iOS)
        let settings = URLSessionConfiguration.default
        settings.isDiscretionary = false
        settings.httpCookieStorage = nil
        settings.tlsMinimumSupportedProtocolVersion = .TLSv12
        settings.timeoutIntervalForResource = 15 * 60
        #else
        let settings = URLSessionConfiguration.ephemeral
        #endif
        settings.httpShouldSetCookies = false
        settings.urlCredentialStorage = nil
        settings.urlCache = nil
        settings.httpMaximumConnectionsPerHost = 6
        settings.timeoutIntervalForRequest = 30
        #if os(iOS)
        configuration = settings
        #else
        settings.timeoutIntervalForResource = 15 * 60
        session = URLSession(configuration: settings, delegate: ResourceRedirects(), delegateQueue: nil)
        #endif
    }

    public func run(to cache: URL, progress: @Sendable (Progress) async -> Void) async throws {
        #if os(iOS)
        try await Transfers.shared.connect(cache, configuration: configuration)
        defer { Transfers.shared.stop() }
        #else
        defer { session.finishTasksAndInvalidate() }
        #endif
        let fm = FileManager.default
        try fm.createDirectory(at: cache, withIntermediateDirectories: true)
        let version = ResourceProbe.targetVersion
        guard version == "26.3" else { throw Failure.unavailableVersion }
        let versionFile = cache.appendingPathComponent("version.json")
        try await save(Self.versionURL, checksum: Self.versionSHA1, size: nil,
                       maximum: Self.maximumMetadata, at: versionFile, sha256: Self.versionSHA256)
        let files = try JSONDecoder().decode(VersionFiles.self, from: Data(contentsOf: versionFile))
        guard files.id == version, let client = files.downloads["client"] else {
            throw Failure.unexpectedMetadata
        }
        let indexFile = cache.appendingPathComponent("asset-index.json")
        try await save(files.assetIndex.url, checksum: files.assetIndex.sha1, size: files.assetIndex.size,
                       maximum: Self.maximumMetadata, at: indexFile)
        let index = try JSONDecoder().decode(ObjectIndex.self, from: Data(contentsOf: indexFile))
        guard !index.objects.isEmpty, index.objects.count <= 100_000 else { throw Failure.unexpectedMetadata }

        var assets: [String: Int64] = [:]
        for asset in index.objects.values {
            guard Self.isDigest(asset.hash), asset.size >= 0, asset.size <= Self.maximumFile else {
                throw Failure.unexpectedMetadata
            }
            if let previous = assets.updateValue(asset.size, forKey: asset.hash), previous != asset.size {
                throw Failure.unexpectedMetadata
            }
        }
        guard assets.values.reduce(0, +) <= Int64(8 * 1024 * 1024 * 1024) else {
            throw Failure.unexpectedMetadata
        }
        let root = cache.appendingPathComponent("assets", isDirectory: true)
            .appendingPathComponent("objects", isDirectory: true)
        var downloads = [Download(file: client, destination: cache.appendingPathComponent("client.jar"))]
        for (hash, size) in assets.sorted(by: { $0.key < $1.key }) {
            let prefix = String(hash.prefix(2))
            let url = URL(string: "https://resources.download.minecraft.net/\(prefix)/\(hash)")!
            let local = root.appendingPathComponent(prefix, isDirectory: true).appendingPathComponent(hash)
            downloads.append(Download(file: File(url: url, sha1: hash, size: size), destination: local))
        }
        let total = downloads.count
        var verified = 0
        await progress(Progress(verifiedFiles: verified, totalFiles: total))
        #if os(iOS)
        // Keep a rolling backlog in the daemon without creating up to 100k tasks.
        let window = 12
        #else
        let window = 6
        #endif
        try await withThrowingTaskGroup(of: Void.self) { group in
            for (offset, request) in downloads.enumerated() {
                try Task.checkCancellation()
                if offset - verified == window {
                    _ = try await group.next()
                    verified += 1
                    await progress(Progress(verifiedFiles: verified, totalFiles: total))
                }
                group.addTask {
                    try await save(request.file.url, checksum: request.file.sha1, size: request.file.size,
                                   maximum: Self.maximumFile, at: request.destination)
                }
            }
            for try await _ in group {
                verified += 1
                await progress(Progress(verifiedFiles: verified, totalFiles: total))
            }
        }
    }

    static func isOfficial(_ url: URL) -> Bool {
        url.scheme == "https" && url.user == nil && url.password == nil
        && (url.port == nil || url.port == 443)
        && url.host.map { officialHosts.contains($0.lowercased()) } == true
    }

    static func domesticMirror(for url: URL) -> URL? {
        guard isOfficial(url),
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        if url.host?.lowercased() == "resources.download.minecraft.net" {
            components.percentEncodedPath = "/assets" + components.percentEncodedPath
        }
        components.host = mirrorHost
        components.port = nil
        return components.url
    }

    private static func isMirrorEntry(_ url: URL) -> Bool {
        url.host?.lowercased() == mirrorHost && isSecureTransport(url)
    }

    static func isAllowed(_ url: URL, mirrored: Bool) -> Bool {
        if isOfficial(url) { return true }
        guard mirrored, isSecureTransport(url), let host = url.host?.lowercased() else { return false }
        // Other CDN hosts are not assumed to be trusted: fall back to Mojang.
        return host == mirrorHost || host.hasSuffix(".bangbang93.com")
            || host.hasSuffix(".sakura.sld.tw") || host == "mirrors.cernet.edu.cn"
    }

    private static func isSecureTransport(_ url: URL) -> Bool {
        url.scheme == "https" && url.user == nil && url.password == nil
            && (url.port == nil || url.port == 443)
    }

    static func isDigest(_ value: String) -> Bool {
        value.utf8.count == 40 && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    static func matches(_ file: URL, sha1: String, size: Int64?, limit: Int64) throws -> Bool {
        guard let info = try? file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey]),
              info.isRegularFile == true, info.isSymbolicLink != true, let count = info.fileSize,
              Int64(count) <= limit, size.map({ $0 == Int64(count) }) ?? true else { return false }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hash = Insecure.SHA1() // Publisher-supplied integrity check, not an authentication primitive.
        var bytes: Int64 = 0
        while let chunk = try handle.read(upToCount: 64 * 1024), !chunk.isEmpty {
            try Task.checkCancellation()
            bytes += Int64(chunk.count)
            guard bytes <= limit else { return false }
            hash.update(data: chunk)
        }
        return bytes == Int64(count) && hash.finalize().map { String(format: "%02x", Int($0)) }.joined() == sha1
    }

    private func stagedDownload(_ url: URL, atMost size: Int64) async throws -> URL {
        let mirrored = Self.isMirrorEntry(url)
        guard Self.isOfficial(url) || mirrored else { throw Failure.unsupportedSource }
        #if os(iOS)
        return try await Transfers.shared.fetch(url, limit: size)
        #else
        let (file, response) = try await session.download(from: url)
        do {
            guard let http = response as? HTTPURLResponse, let end = http.url, Self.isAllowed(end, mirrored: mirrored) else {
                throw Failure.unsupportedSource
            }
            guard (200..<300).contains(http.statusCode) else { throw Failure.httpStatus(http.statusCode) }
            let metadata = try file.resourceValues(forKeys: [.fileSizeKey])
            guard let length = metadata.fileSize, Int64(length) <= size else { throw Failure.invalidLength }
            return file
        } catch {
            try? FileManager.default.removeItem(at: file)
            throw error
        }
        #endif
    }

    static func verifiedInput(_ file: URL, checksum: String, size: Int64?, maximum: Int64,
                              sha256: String?) throws -> Bool {
        guard try matches(file, sha1: checksum, size: size, limit: maximum) else { return false }
        guard let sha256 else { return true }
        let digest = SHA256.hash(data: try Data(contentsOf: file))
        return digest.map { String(format: "%02x", Int($0)) }.joined() == sha256
    }

    func save(
        _ url: URL, checksum: String, size: Int64?, maximum: Int64, at destination: URL,
        sha256: String? = nil
    ) async throws {
        try Task.checkCancellation()
        guard Self.isOfficial(url) else { throw Failure.unsupportedSource }
        guard Self.isDigest(checksum), size.map({ (0...maximum).contains($0) }) ?? true else {
            throw Failure.unexpectedMetadata
        }

        func verified(_ file: URL) throws -> Bool {
            try Self.verifiedInput(file, checksum: checksum, size: size, maximum: maximum, sha256: sha256)
        }
        if try verified(destination) { return }

        let fm = FileManager.default
        var selected: URL?
        var useMirror = await mirrorHealth.canTry()
        #if os(iOS)
        useMirror = await Transfers.shared.preferMirror(for: url, defaultValue: useMirror)
        #endif
        if useMirror, let mirror = Self.domesticMirror(for: url) {
            do {
                let staged = try await stagedDownload(mirror, atMost: size ?? maximum)
                do {
                    guard try verified(staged) else { throw Failure.checksumMismatch }
                    selected = staged
                    await mirrorHealth.succeeded()
                } catch {
                    if !Task.isCancelled { try? fm.removeItem(at: staged) }
                    throw error
                }
            } catch {
                try Task.checkCancellation()
                await mirrorHealth.failed()
            }
        }

        if selected == nil {
            let staged = try await stagedDownload(url, atMost: size ?? maximum)
            do {
                guard try verified(staged) else { throw Failure.checksumMismatch }
                selected = staged
            } catch {
                if !Task.isCancelled { try? fm.removeItem(at: staged) }
                throw error
            }
        }
        guard let temporary = selected else { throw Failure.unexpectedMetadata }
        defer { if !Task.isCancelled { try? fm.removeItem(at: temporary) } }
        let parent = destination.deletingLastPathComponent()
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        try Task.checkCancellation()
        if fm.fileExists(atPath: destination.path) {
            _ = try fm.replaceItemAt(destination, withItemAt: temporary)
        } else {
            try fm.moveItem(at: temporary, to: destination)
        }
    }
}

extension OfficialResourceDownloader {
    // Never use a server filename, task description or a previous sandbox path.
    static func inboxFile(for source: URL, in directory: URL) -> URL {
        let key = SHA256.hash(data: Data(source.absoluteString.utf8))
            .map { String(format: "%02x", Int($0)) }.joined()
        return directory.appendingPathComponent(key)
    }

    static func stage(_ file: URL, response: URLResponse?, source: URL,
                      directory: URL, limit: Int64) throws -> URL {
        guard isOfficial(source) || isMirrorEntry(source),
              let http = response as? HTTPURLResponse, let end = http.url,
              isAllowed(end, mirrored: isMirrorEntry(source)) else { throw Failure.unsupportedSource }
        guard (200..<300).contains(http.statusCode) else { throw Failure.httpStatus(http.statusCode) }
        guard let length = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              Int64(length) <= limit else { throw Failure.invalidLength }
        let target = inboxFile(for: source, in: directory)
        try FileManager.default.moveItem(at: file, to: target)
        return target
    }

    // The serial delegate queue owns all mutable state. Only save() may
    // promote inbox bytes after checking the freshly verified manifest.
    final class Transfers: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
        static let shared = Transfers()
        private let queue: OperationQueue = {
            let q = OperationQueue()
            q.maxConcurrentOperationCount = 1
            return q
        }()
        private var session: URLSession!
        private var directory: URL!
        private var live: [URL: URLSessionTask] = [:]
        private var waiting: [URL: CheckedContinuation<URL, Error>] = [:]
        private var limits: [URL: Int64] = [:]
        private var staged: [Int: Result<URL, Error>] = [:]

        func connect(_ cache: URL, configuration: URLSessionConfiguration) async throws {
            let inbox = cache.appendingPathComponent(".incoming", isDirectory: true)
            try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
            await withCheckedContinuation { ready in
                queue.addOperation { [self] in
                    directory = inbox
                    if session == nil {
                        session = URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
                    }
                    // URLSession dispatches this completion on its delegate queue.
                    session.getAllTasks { [self] tasks in
                        for task in tasks {
                            guard let url = task.originalRequest?.url,
                                  isOfficial(url) || isMirrorEntry(url),
                                  task is URLSessionDownloadTask,
                                  task.state == .running || task.state == .suspended,
                                  live[url] == nil || live[url] === task else {
                                task.cancel()
                                continue
                            }
                            live[url] = task
                            if task.state == .suspended { task.resume() }
                        }
                        ready.resume()
                    }
                }
            }
        }

        func preferMirror(for url: URL, defaultValue: Bool) async -> Bool {
            await withCheckedContinuation { reply in
                queue.addOperation { [self] in
                    func exists(_ source: URL) -> Bool {
                        live[source] != nil || FileManager.default.fileExists(
                            atPath: inboxFile(for: source, in: directory).path)
                    }
                    let mirror = domesticMirror(for: url)
                    reply.resume(returning: !exists(url) && (defaultValue || mirror.map(exists) == true))
                }
            }
        }

        func stop() {
            queue.addOperation { [self] in
                for task in live.values { task.cancel() }
                live.removeAll()
                for waiter in waiting.values { waiter.resume(throwing: CancellationError()) }
                waiting.removeAll()
                limits.removeAll()
            }
        }

        func fetch(_ url: URL, limit: Int64) async throws -> URL {
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    queue.addOperation { [self] in
                        guard isOfficial(url) || isMirrorEntry(url), waiting[url] == nil else {
                            continuation.resume(throwing: Failure.unsupportedSource)
                            return
                        }
                        let file = inboxFile(for: url, in: directory)
                        if live[url] == nil && FileManager.default.fileExists(atPath: file.path) {
                            continuation.resume(returning: file)
                            return
                        }
                        waiting[url] = continuation
                        limits[url] = limit
                        if live[url] == nil {
                            let task = session.downloadTask(with: url)
                            live[url] = task
                            task.resume()
                        }
                    }
                    if Task.isCancelled { stop() }
                }
            } onCancel: { self.stop() }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            let original = task.originalRequest?.url
            let mirrored = original.map(OfficialResourceDownloader.isMirrorEntry) == true
            let allowed = request.url.map { OfficialResourceDownloader.isAllowed($0, mirrored: mirrored) } == true
            completionHandler(allowed ? request : nil)
        }

        func urlSession(_ session: URLSession, downloadTask task: URLSessionDownloadTask,
                        didFinishDownloadingTo location: URL) {
            guard let source = task.originalRequest?.url,
                  live[source] == nil || live[source] === task else { return }
            staged[task.taskIdentifier] = Result {
                try stage(location, response: task.response, source: source,
                          directory: directory, limit: limits[source] ?? maximumFile)
            }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            let result = staged.removeValue(forKey: task.taskIdentifier)
            guard let source = task.originalRequest?.url, live[source] === task else { return }
            live[source] = nil
            limits[source] = nil
            let waiter = waiting.removeValue(forKey: source)
            if let error {
                waiter?.resume(throwing: error)
            } else {
                waiter?.resume(with: result ?? .failure(Failure.invalidLength))
            }
        }
    }
}
