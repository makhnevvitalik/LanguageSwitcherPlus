// SPDX-FileCopyrightText: 2026 Vitalik Makhnev
// SPDX-License-Identifier: MIT AND LicenseRef-Commons-Clause-1.0

import Foundation
@testable import LanguageSwitcherMacOS
import XCTest

@MainActor
final class ReleaseUpdateInstallerTests: XCTestCase {
    private let release = AvailableRelease(tag: "v1.2.0", url: URL(string: "https://github.com/example/app/releases/tag/v1.2.0")!,
                                           canInstall: true)

    func testQuitsOnlyAfterOpeningAndLeavesAcceptedDiskImageForFinder() async throws {
        let image = try makeDiskImage()
        defer { image.remove() }
        var actions: [String] = []
        let installer = ReleaseUpdateInstaller(prepare: { _ in image }, open: { url in
            XCTAssertEqual(url, image.url)
            actions.append("open")
            return true
        }, quit: { actions.append("quit") })

        XCTAssertTrue(installer.install(release))
        XCTAssertEqual(installer.state, .downloading(release))
        XCTAssertFalse(installer.install(release))
        await waitUntilFinished(installer)

        XCTAssertEqual(actions, ["open", "quit"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: image.url.path))
        XCTAssertEqual(installer.state, .idle)
    }

    func testOpeningFailureRemovesDiskImageAndAllowsRetry() async throws {
        let image = try makeDiskImage()
        defer { image.remove() }
        let installer = ReleaseUpdateInstaller(prepare: { _ in image }, open: { _ in false }, quit: {
            XCTFail("The app must stay open when the DMG cannot be opened")
        })

        XCTAssertTrue(installer.install(release))
        await waitUntilFinished(installer)

        XCTAssertEqual(installer.state, .failed(release, .openDiskImage))
        XCTAssertFalse(FileManager.default.fileExists(atPath: image.directory.path))
        installer.clearFailure()
        XCTAssertEqual(installer.state, .idle)
    }

    func testCancellingPreparationRemovesImageWithoutOpeningOrQuitting() async throws {
        let image = try makeDiskImage()
        defer { image.remove() }
        let preparing = expectation(description: "prepare began")
        var finish: CheckedContinuation<ReleaseUpdateDownload.DiskImage, Never>?
        let installer = ReleaseUpdateInstaller(prepare: { _ in
            await withCheckedContinuation { continuation in
                finish = continuation
                preparing.fulfill()
            }
        }, open: { _ in
            XCTFail("A cancelled update must never open the DMG")
            return true
        }, quit: { XCTFail("A cancelled update must never quit the app") })

        XCTAssertTrue(installer.install(release))
        await fulfillment(of: [preparing], timeout: 1)
        installer.cancel()
        let continuation = try XCTUnwrap(finish)
        continuation.resume(returning: image)
        await waitUntilFinished(installer)

        XCTAssertEqual(installer.state, .idle)
        XCTAssertFalse(FileManager.default.fileExists(atPath: image.directory.path))
    }

    func testVerificationFailureLeavesAppOpen() async {
        let installer = ReleaseUpdateInstaller(prepare: { _ in
            throw ReleaseUpdatePackage.VerificationError.invalidManifest
        }, open: { _ in
            XCTFail("Unverified updates must never open")
            return true
        }, quit: { XCTFail("An update that failed verification must never quit the app") })

        XCTAssertTrue(installer.install(release))
        await waitUntilFinished(installer)
        XCTAssertEqual(installer.state, .failed(release, .verification))
    }

    func testCacheCleanupKeepsRecentAndUnownedEntries() throws {
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try manager.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: root) }
        let expired = root.appendingPathComponent(UUID().uuidString)
        let recent = root.appendingPathComponent(UUID().uuidString)
        let unowned = root.appendingPathComponent("other-cache")
        let alias = root.appendingPathComponent(UUID().uuidString)
        for directory in [expired, recent, unowned] {
            try manager.createDirectory(at: directory, withIntermediateDirectories: false)
        }
        try manager.createSymbolicLink(at: alias, withDestinationURL: unowned)
        let creationDate = Date().addingTimeInterval(-8 * 24 * 60 * 60)
        for directory in [expired, unowned] {
            try manager.setAttributes([.creationDate: creationDate], ofItemAtPath: directory.path)
        }

        ReleaseUpdateDownload.removeStaleDownloads(in: root)

        XCTAssertFalse(manager.fileExists(atPath: expired.path))
        XCTAssertTrue(manager.fileExists(atPath: recent.path))
        XCTAssertTrue(manager.fileExists(atPath: unowned.path))
        XCTAssertTrue(manager.fileExists(atPath: alias.path))
    }

    private func waitUntilFinished(_ installer: ReleaseUpdateInstaller) async {
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(1)
        while installer.state == .downloading(release), clock.now < deadline {
            try? await clock.sleep(for: .milliseconds(5))
        }
    }

    private func makeDiskImage() throws -> ReleaseUpdateDownload.DiskImage {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        let file = directory.appendingPathComponent("update.dmg")
        try Data("fixture".utf8).write(to: file)
        return ReleaseUpdateDownload.DiskImage(url: file, directory: directory)
    }
}
