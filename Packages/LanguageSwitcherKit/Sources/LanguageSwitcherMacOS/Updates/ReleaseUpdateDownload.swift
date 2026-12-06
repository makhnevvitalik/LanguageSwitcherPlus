// SPDX-FileCopyrightText: 2026 Vitalik Makhnev
// SPDX-License-Identifier: MIT AND LicenseRef-Commons-Clause-1.0

import CoreServices
import Foundation

struct ReleaseUpdateDownload {
    struct DiskImage {
        let url: URL
        let directory: URL

        func remove() {
            try? FileManager.default.removeItem(at: directory)
        }
    }

    let repositoryURL: URL
    let assetStem: String
    let bundleIdentifier: String
    let certificateSHA1: String
    let certificateSHA256: String
    let installedBundle: Bundle

    func prepare(_ release: AvailableRelease) async throws -> DiskImage {
        try Task.checkCancellation()
        guard let installed = ReleaseUpdatePackage.Identity(bundle: installedBundle, identifier: bundleIdentifier),
              let name = ReleaseUpdatePackage.diskImageName(assetStem: assetStem, releaseTag: release.tag) else {
            throw ReleaseUpdatePackage.VerificationError.invalidInstalledApp
        }
        let key = try ReleaseUpdatePackage.signingKey(at: installedBundle.bundleURL.resolvingSymlinksInPath(),
                                                      bundleIdentifier: bundleIdentifier,
                                                      certificateSHA1: certificateSHA1, certificateSHA256: certificateSHA256)
        let assets = try assetsURL(tag: release.tag)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 120
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }

        let manifest = try await Self.manifest(at: assets.appendingPathComponent(ReleaseUpdatePackage.manifestName),
                                               using: session)
        let package = try ReleaseUpdatePackage.verified(manifest, key: key, releaseTag: release.tag, installed: installed)
        let source = assets.appendingPathComponent(name)
        let (file, response) = try await session.download(from: source, delegate: AssetRequest(maximumBytes: package.dmg.bytes))
        defer { try? FileManager.default.removeItem(at: file) }
        try Task.checkCancellation()
        try Self.validate(response)
        return try stage(file, named: name, source: source, asset: package.dmg)
    }

    private func assetsURL(tag: String) throws -> URL {
        let parts = repositoryURL.path.split(separator: "/")
        guard repositoryURL.scheme == "https", repositoryURL.host?.lowercased() == "github.com",
              repositoryURL.user == nil, repositoryURL.password == nil, repositoryURL.port == nil,
              repositoryURL.query == nil, repositoryURL.fragment == nil, parts.count == 2,
              parts.allSatisfy({ ReleaseUpdatePackage.isNameComponent(String($0)) }) else {
            throw URLError(.badURL)
        }
        return repositoryURL.appendingPathComponent("releases").appendingPathComponent("download").appendingPathComponent(tag)
    }

    private static func manifest(at source: URL, using session: URLSession) async throws -> Data {
        let limit = ReleaseUpdatePackage.manifestLimit
        let (stream, response) = try await session.bytes(from: source, delegate: AssetRequest(maximumBytes: limit))
        try validate(response)
        guard response.expectedContentLength <= limit else { throw ReleaseUpdatePackage.VerificationError.invalidManifest }
        var envelope = Data()
        for try await byte in stream {
            guard Int64(envelope.count) < limit else { throw ReleaseUpdatePackage.VerificationError.invalidManifest }
            envelope.append(byte)
        }
        return envelope
    }

    private func stage(_ file: URL, named name: String, source: URL, asset: ReleaseUpdatePackage.Asset) throws -> DiskImage {
        let manager = FileManager.default
        let caches = try manager.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let updates = caches.appendingPathComponent("\(bundleIdentifier).Updates", isDirectory: true)
        try manager.createDirectory(at: updates, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard try updates.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        Self.removeStaleDownloads(in: updates)
        try Task.checkCancellation()
        let directory = updates.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let image = DiskImage(url: directory.appendingPathComponent(name), directory: directory)
        do {
            try manager.moveItem(at: file, to: image.url)
            try asset.verify(image.url)
            try quarantine(image.url, source: source)
            try Task.checkCancellation()
            return image
        } catch {
            image.remove()
            throw error
        }
    }

    static func removeStaleDownloads(in updates: URL) {
        let manager = FileManager.default
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .creationDateKey]
        guard let entries = try? manager.contentsOfDirectory(at: updates, includingPropertiesForKeys: Array(keys)) else { return }
        // Keep recently handed-off images available to Finder, and reclaim old images left after a process exit.
        let cutoff = Date().addingTimeInterval(-7 * 24 * 60 * 60)
        for entry in entries {
            guard UUID(uuidString: entry.lastPathComponent) != nil,
                  let properties = try? entry.resourceValues(forKeys: keys),
                  properties.isDirectory == true, properties.isSymbolicLink == false,
                  let created = properties.creationDate, created < cutoff else { continue }
            try? manager.removeItem(at: entry)
        }
    }

    private func quarantine(_ file: URL, source: URL) throws {
        var file = file
        guard try file.resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties == nil else { return }
        var values = URLResourceValues()
        values.quarantineProperties = [
            kLSQuarantineTypeKey as String: kLSQuarantineTypeOtherDownload,
            kLSQuarantineAgentNameKey as String: assetStem,
            kLSQuarantineTimeStampKey as String: Date(),
            kLSQuarantineDataURLKey as String: source
        ]
        try file.setResourceValues(values)
        guard try file.resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties != nil else {
            throw ReleaseUpdatePackage.VerificationError.invalidDiskImage
        }
    }

    private static func validate(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              let url = http.url, AssetRequest.allows(url) else { throw URLError(.badServerResponse) }
    }
}

private final class AssetRequest: NSObject, URLSessionDownloadDelegate, Sendable {
    private let maximumBytes: Int64

    init(maximumBytes: Int64) { self.maximumBytes = maximumBytes }

    static func allows(_ url: URL) -> Bool {
        guard url.scheme == "https", url.user == nil, url.password == nil, url.port == nil,
              let host = url.host?.lowercased() else { return false }
        return host == "github.com" || host == "release-assets.githubusercontent.com" || host == "objects.githubusercontent.com"
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(request.url.map(Self.allows) == true ? request : nil)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if totalBytesWritten > maximumBytes || totalBytesExpectedToWrite > maximumBytes { downloadTask.cancel() }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}
}
