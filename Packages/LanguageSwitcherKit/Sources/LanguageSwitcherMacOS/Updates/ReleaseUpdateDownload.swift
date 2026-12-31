// SPDX-FileCopyrightText: 2026 Vitalik Makhnev
// SPDX-License-Identifier: MIT AND LicenseRef-Commons-Clause-1.0

import CoreServices
import Foundation

struct ReleaseUpdateDownload {
    struct SaveError: Error {}

    let repositoryURL: URL
    let assetStem: String
    let bundleIdentifier: String
    let certificateSHA1: String
    let certificateSHA256: String
    let installedBundle: Bundle

    func save(_ release: AvailableRelease,
              choosingDestination: @MainActor (String) async -> ReleaseUpdateDestination?) async throws -> URL? {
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
        try package.dmg.verify(file)
        guard let destination = await choosingDestination(name) else { return nil }
        try Task.checkCancellation()
        try Self.saveVerifiedImage(file, to: destination.url, source: source, agent: assetStem, asset: package.dmg)
        ReleaseUpdateImageCleanup.record(destination, package: package)
        return destination.url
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

    static func saveVerifiedImage(_ file: URL, to destination: URL, source: URL, agent: String,
                                  asset: ReleaseUpdatePackage.Asset) throws {
        let manager = FileManager.default
        do {
            // The save panel grants access to this file. Copy straight from the
            // network temporary file to preserve the user-selected destination.
            try manager.copyItem(at: file, to: destination)
        } catch {
            throw SaveError()
        }

        do {
            try asset.verify(destination)
            try quarantine(destination, source: source, agent: agent)
        } catch {
            try? manager.removeItem(at: destination)
            if error is ReleaseUpdatePackage.VerificationError || error is CancellationError { throw error }
            throw SaveError()
        }
    }

    private static func quarantine(_ file: URL, source: URL, agent: String) throws {
        var file = file
        guard try file.resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties == nil else { return }
        var values = URLResourceValues()
        values.quarantineProperties = [
            kLSQuarantineTypeKey as String: kLSQuarantineTypeOtherDownload,
            kLSQuarantineAgentNameKey as String: agent,
            kLSQuarantineTimeStampKey as String: Date(),
            kLSQuarantineDataURLKey as String: source
        ]
        try file.setResourceValues(values)
        guard try file.resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties != nil else {
            throw SaveError()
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
