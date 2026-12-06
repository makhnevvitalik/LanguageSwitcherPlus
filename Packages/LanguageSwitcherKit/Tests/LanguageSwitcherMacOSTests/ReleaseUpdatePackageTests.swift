// SPDX-FileCopyrightText: 2026 Vitalik Makhnev
// SPDX-License-Identifier: MIT AND LicenseRef-Commons-Clause-1.0

import Foundation
@testable import LanguageSwitcherMacOS
import Security
import XCTest

final class ReleaseUpdatePackageTests: XCTestCase {
    private let sha256OfABC = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
    private let installed = ReleaseUpdatePackage.Identity(version: "1.1.0", build: 8)

    func testAcceptsMatchingSignedManifestWithoutZip() throws {
        let privateKey = try makeSigningKey()
        let package = try ReleaseUpdatePackage.verified(
            envelope(signedBy: privateKey), key: publicKey(of: privateKey), releaseTag: "v1.2.0", installed: installed
        )
        XCTAssertEqual(package.dmg.bytes, 3)
        XCTAssertEqual(package.dmg.sha256, sha256OfABC)
    }

    func testRejectsManifestFromAnotherSignerOrWithAlteredPayload() throws {
        let privateKey = try makeSigningKey()
        let otherKey = try makeSigningKey()
        let verifiedKey = try publicKey(of: privateKey)
        XCTAssertThrowsError(try ReleaseUpdatePackage.verified(
            envelope(signedBy: otherKey), key: verifiedKey, releaseTag: "v1.2.0", installed: installed
        ))
        XCTAssertThrowsError(try ReleaseUpdatePackage.verified(
            envelope(signedBy: privateKey, alterPayload: true), key: verifiedKey,
            releaseTag: "v1.2.0", installed: installed
        ))
    }

    func testRejectsInvalidMetadataAndUpdatesThatDoNotIncreaseBothVersionAndBuild() throws {
        let privateKey = try makeSigningKey()
        let verifiedKey = try publicKey(of: privateKey)
        let invalid: [([String: Any], String)] = [
            (["format": 2], "v1.2.0"),
            (["version": "1.1.0"], "v1.1.0"),
            (["version": "1.0.9"], "v1.0.9"),
            (["version": "1.02.0"], "v1.02.0"),
            (["build": 8], "v1.2.0"),
            (["build": 7], "v1.2.0"),
            (["dmg": ["bytes": 0, "sha256": sha256OfABC]], "v1.2.0"),
            (["dmg": ["bytes": 3, "sha256": "bad-digest"]], "v1.2.0"),
            ([:], "v1.3.0")
        ]
        for (fields, tag) in invalid {
            XCTAssertThrowsError(try ReleaseUpdatePackage.verified(
                envelope(signedBy: privateKey, fields: fields), key: verifiedKey, releaseTag: tag, installed: installed
            ), "\(fields), \(tag)")
        }
    }

    func testImageVerificationChecksFileContentsAndSize() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("update.dmg")
        let symlink = directory.appendingPathComponent("linked.dmg")
        let asset = ReleaseUpdatePackage.Asset(bytes: 3, sha256: sha256OfABC)

        try Data("abc".utf8).write(to: file)
        try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: file)
        XCTAssertNoThrow(try asset.verify(file))
        XCTAssertThrowsError(try asset.verify(symlink))
        try Data("abd".utf8).write(to: file)
        XCTAssertThrowsError(try asset.verify(file))
        try Data("abcd".utf8).write(to: file)
        XCTAssertThrowsError(try asset.verify(file))
    }

    private func makeSigningKey() throws -> SecKey {
        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeySizeInBits as String: 2048
        ]
        return try XCTUnwrap(SecKeyCreateRandomKey(attributes as CFDictionary, nil))
    }

    private func publicKey(of privateKey: SecKey) throws -> SecKey {
        try XCTUnwrap(SecKeyCopyPublicKey(privateKey))
    }

    private func envelope(signedBy key: SecKey, fields: [String: Any] = [:], alterPayload: Bool = false) throws -> Data {
        let manifest = ["format": 1, "version": "1.2.0", "build": 9,
                        "dmg": ["bytes": 3, "sha256": sha256OfABC]].merging(fields) { _, override in override }
        var data = try JSONSerialization.data(withJSONObject: manifest)
        let signature = try XCTUnwrap(SecKeyCreateSignature(key, .rsaSignatureMessagePKCS1v15SHA256,
                                                           data as CFData, nil)) as Data
        if alterPayload { data.append(0x20) }
        return try JSONSerialization.data(withJSONObject: [
            "manifest": data.base64EncodedString(), "signature": signature.base64EncodedString()
        ])
    }
}
