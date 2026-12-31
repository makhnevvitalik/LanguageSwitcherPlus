// SPDX-FileCopyrightText: 2026 Vitalik Makhnev
// SPDX-License-Identifier: MIT AND LicenseRef-Commons-Clause-1.0

import CryptoKit
import Foundation
@testable import LanguageSwitcherMacOS
import XCTest

final class ReleaseUpdateImageCleanupTests: XCTestCase {
    private let manager = FileManager.default
    private let installed = ReleaseUpdatePackage.Identity(version: "1.4.0", build: 14)
    private let contents = Data("verified".utf8)
    private typealias Cleanup = ReleaseUpdateImageCleanup

    private func withImage(_ test: (URL, Cleanup.Receipt) throws -> Void) throws {
        let directory = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try manager.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: directory) }
        let file = directory.appendingPathComponent("My update.dmg")
        try contents.write(to: file)
        let hash = SHA256.hash(data: contents).map { String(format: "%02x", $0) }.joined()
        let package = ReleaseUpdatePackage(format: 1, version: installed.version, build: installed.build,
                                           dmg: .init(bytes: Int64(contents.count), sha256: hash))
        let receipt = try XCTUnwrap(Cleanup.Receipt(file: file, package: package, bookmark: Data()))
        try test(file, receipt)
    }

    func testOlderBuildKeepsTheRequestButSavingWithoutConsentRevokesIt() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try withImage { file, receipt in
            let key = "pendingUpdateImageCleanup"
            let data = try PropertyListEncoder().encode(receipt)
            defaults.set(data, forKey: key)
            Cleanup.run(installed: .init(version: "1.3.0", build: 13), defaults: defaults)
            XCTAssertEqual(defaults.data(forKey: key), data)
            let package = ReleaseUpdatePackage(format: 1, version: installed.version, build: installed.build,
                                               dmg: .init(bytes: 8, sha256: String(repeating: "0", count: 64)))
            Cleanup.record(.init(url: file, moveToTrashAfterUpdate: false), package: package, defaults: defaults)
            XCTAssertNil(defaults.data(forKey: key))
            XCTAssertEqual(try Data(contentsOf: file), contents)
        }
    }

    func testOnlyExactInstalledBuildCanEjectAndTrash() throws {
        try withImage { file, receipt in
            var actions: [String] = []
            for target in [ReleaseUpdatePackage.Identity(version: "1.3.0", build: 14),
                           .init(version: "1.4.0", build: 13), installed] {
                try receipt.cleanUp(file: file, installed: target, detach: {
                    XCTAssertEqual($0, file)
                    actions.append("eject")
                }, trash: {
                    XCTAssertEqual($0, file)
                    actions.append("trash")
                })
            }
            XCTAssertEqual(actions, ["eject", "trash"])
        }
        XCTAssertFalse(Cleanup.isInstalled(at: URL(fileURLWithPath: "/Volumes/Update/Plus.app")))
        XCTAssertTrue(Cleanup.isInstalled(at: URL(fileURLWithPath: "/Applications/Plus.app")))
    }

    func testChangedMovedReplacedOrLinkedImagesArePreserved() throws {
        try withImage { file, receipt in
            let moved = file.deletingLastPathComponent().appendingPathComponent("renamed.dmg")
            func check(_ url: URL) {
                try? receipt.cleanUp(file: url, installed: installed,
                                     detach: { _ in XCTFail("Unrecognized image") },
                                     trash: { _ in XCTFail("Unrecognized file") })
            }
            try manager.moveItem(at: file, to: moved)
            check(moved)
            try contents.write(to: file)
            check(file)
            try manager.removeItem(at: file)
            try manager.createSymbolicLink(at: file, withDestinationURL: moved)
            check(file)
            try manager.removeItem(at: file)
            try manager.linkItem(at: moved, to: file)
            check(file)
            try manager.removeItem(at: moved)
            try Data("modified".utf8).write(to: file)
            check(file)
        }
    }

    func testBusyImageIsPreservedAndContentsAreRecheckedAfterEjection() throws {
        try withImage { file, receipt in
            let trash: (URL) -> Void = { _ in XCTFail("Must preserve this image") }
            XCTAssertThrowsError(try receipt.cleanUp(file: file, installed: installed, detach: { _ in
                throw CocoaError(.fileWriteUnknown)
            }, trash: trash))
            var detached = false
            try? receipt.cleanUp(file: file, installed: installed, detach: { url in
                detached = true
                try Data("modified".utf8).write(to: url)
            }, trash: trash)
            XCTAssertTrue(detached)
        }
    }

    func testOnlyAnUnambiguousMountOfTheExactImageCanBeEjected() throws {
        let file = URL(fileURLWithPath: "/Users/example/Downloads/Plus.dmg")
        func mount(_ points: [String]) throws -> String? {
            let images = points.map { ["image-path": file.path, "system-entities": [["mount-point": $0]]] as [String: Any] }
                + [["image-path": "/other/Plus.dmg", "system-entities": [["mount-point": "/Volumes/Plus"]]]]
            let data = try PropertyListSerialization.data(fromPropertyList: ["images": images], format: .binary, options: 0)
            return try Cleanup.mountPoint(for: file, info: data)
        }
        XCTAssertNil(try mount([]))
        XCTAssertEqual(try mount(["/Volumes/Plus 1"]), "/Volumes/Plus 1")
        XCTAssertThrowsError(try mount(["/Volumes/Plus 1", "/Volumes/Plus 2"]))
        XCTAssertThrowsError(try mount(["/"]))
    }
}
