// SPDX-FileCopyrightText: 2026 Vitalik Makhnev
// SPDX-License-Identifier: MIT AND LicenseRef-Commons-Clause-1.0

import CryptoKit
import Foundation
@testable import LanguageSwitcherMacOS
import XCTest

@MainActor
final class ReleaseUpdateInstallerTests: XCTestCase {
    private let release = AvailableRelease(tag: "v1.2.0", url: URL(string: "https://github.com/example/app/releases/tag/v1.2.0")!,
                                           canInstall: true)
    private let destination = URL(fileURLWithPath: "/Users/example/Downloads/update.dmg")

    func testRevealsAndQuitsOnlyAfterUserChoosesDestinationAndSaveFinishes() async {
        let destination = self.destination
        var actions: [String] = []
        let installer = ReleaseUpdateInstaller(save: { _, choose in
            actions.append("verified")
            let choice = await choose("update.dmg")
            XCTAssertEqual(choice?.moveToTrashAfterUpdate, true)
            actions.append("saved")
            return choice?.url
        }, reveal: { url in
            XCTAssertEqual(url, destination)
            actions.append("reveal")
        }, quit: { actions.append("quit") })

        XCTAssertTrue(installer.install(release) { name in
            XCTAssertEqual(name, "update.dmg")
            XCTAssertEqual(installer.state, .choosingDestination(self.release))
            XCTAssertFalse(installer.install(self.release) { _ in nil })
            actions.append("chose")
            return .init(url: destination, moveToTrashAfterUpdate: true)
        })
        XCTAssertEqual(installer.state, .downloading(release))
        XCTAssertFalse(installer.install(release) { _ in nil })
        await waitUntilFinished(installer)

        XCTAssertEqual(actions, ["verified", "chose", "saved", "reveal", "quit"])
        XCTAssertEqual(installer.state, .idle)
    }

    func testDismissedSavePanelLeavesAppOpenAndAllowsRetry() async {
        var choices = 0
        let installer = ReleaseUpdateInstaller(save: { _, choose in await choose("update.dmg")?.url },
            reveal: { _ in XCTFail("A cancelled save must never reveal the image") },
            quit: { XCTFail("A cancelled save must never quit the app") })

        for _ in 0..<2 {
            XCTAssertTrue(installer.install(release) { _ in choices += 1; return nil })
            await waitUntilFinished(installer)
            XCTAssertEqual(installer.state, .idle)
        }
        XCTAssertEqual(choices, 2)
    }

    func testCancellationWhileChoosingDestinationPreventsHandoff() async throws {
        let chooser = expectation(description: "choosing destination")
        var finish: CheckedContinuation<ReleaseUpdateDestination?, Never>?
        let installer = ReleaseUpdateInstaller(save: { _, choose in await choose("update.dmg")?.url },
            reveal: { _ in XCTFail("A cancelled update must never reveal the image") },
            quit: { XCTFail("A cancelled update must never quit the app") })

        XCTAssertTrue(installer.install(release) { _ in
            await withCheckedContinuation { continuation in
                finish = continuation
                chooser.fulfill()
            }
        })
        await fulfillment(of: [chooser], timeout: 1)
        installer.cancel()
        let continuation = try XCTUnwrap(finish)
        continuation.resume(returning: .init(url: destination, moveToTrashAfterUpdate: true))
        await waitUntilFinished(installer)

        XCTAssertEqual(installer.state, .idle)
    }

    func testVerificationFailureDoesNotAskForDestination() async {
        let installer = ReleaseUpdateInstaller(save: { _, _ in
            throw ReleaseUpdatePackage.VerificationError.invalidManifest
        }, reveal: { _ in XCTFail("Unverified updates must never be shown in Finder") },
           quit: { XCTFail("An update that failed verification must never quit the app") })

        XCTAssertTrue(installer.install(release) { _ in
            XCTFail("Unverified updates must never ask for a destination")
            return nil
        })
        await waitUntilFinished(installer)
        XCTAssertEqual(installer.state, .failed(release, .verification))
    }

    func testWriteFailureLeavesAppOpenAndCanBeCleared() async {
        let installer = ReleaseUpdateInstaller(save: { _, _ in throw ReleaseUpdateDownload.SaveError() },
            reveal: { _ in XCTFail("A failed save must never reveal the image") },
            quit: { XCTFail("A failed save must never quit the app") })

        XCTAssertTrue(installer.install(release) { _ in .init(url: self.destination, moveToTrashAfterUpdate: false) })
        await waitUntilFinished(installer)
        XCTAssertEqual(installer.state, .failed(release, .saveDiskImage))
        installer.clearFailure()
        XCTAssertEqual(installer.state, .idle)
    }

    func testSavingPreservesExistingDestinationAndRemovesAnInvalidCopy() throws {
        let manager = FileManager.default
        let directory = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: directory) }
        let download = directory.appendingPathComponent("source.dmg")
        let existing = directory.appendingPathComponent("existing.dmg")
        let unverifiedCopy = directory.appendingPathComponent("unverified.dmg")
        let contents = Data("existing".utf8)
        try contents.write(to: existing)
        try Data("tampered".utf8).write(to: download)
        let expectedHash = SHA256.hash(data: contents).map { String(format: "%02x", $0) }.joined()
        let asset = ReleaseUpdatePackage.Asset(bytes: Int64(contents.count), sha256: expectedHash)
        let origin = URL(string: "https://github.com/example/app/releases/download/v1.2.0/update.dmg")!

        XCTAssertThrowsError(try ReleaseUpdateDownload.saveVerifiedImage(download, to: existing, source: origin,
                                                                          agent: "Test", asset: asset))
        XCTAssertEqual(try Data(contentsOf: existing), contents)
        XCTAssertThrowsError(try ReleaseUpdateDownload.saveVerifiedImage(download, to: unverifiedCopy, source: origin,
                                                                          agent: "Test", asset: asset))
        XCTAssertFalse(manager.fileExists(atPath: unverifiedCopy.path))
    }

    private func waitUntilFinished(_ installer: ReleaseUpdateInstaller) async {
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(1)
        while installer.state.activeRelease != nil, clock.now < deadline {
            try? await clock.sleep(for: .milliseconds(5))
        }
    }
}
