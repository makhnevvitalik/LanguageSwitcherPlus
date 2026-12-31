// SPDX-FileCopyrightText: 2026 Vitalik Makhnev
// SPDX-License-Identifier: MIT AND LicenseRef-Commons-Clause-1.0

import CryptoKit
import Darwin
import Foundation
import Security

struct ReleaseUpdatePackage: Decodable {
    static let manifestName = "LanguageSwitcher-update.json"
    static let manifestLimit: Int64 = 16_384
    static let diskImageLimit: Int64 = 100_000_000

    private static func isLowercaseHexDigit(_ byte: UInt8) -> Bool {
        (48...57).contains(byte) || (97...102).contains(byte)
    }

    struct Identity: Codable, Equatable {
        let version: String
        let build: Int

        init(version: String, build: Int) {
            self.version = version
            self.build = build
        }

        init?(bundle: Bundle, identifier: String) {
            guard bundle.bundleIdentifier == identifier,
                  let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
                  AppVersion(releaseVersion: version) != nil,
                  let rawBuild = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
                  let build = Int(rawBuild), build > 0 else { return nil }
            self.init(version: version, build: build)
        }
    }

    struct Asset: Codable {
        let bytes: Int64
        let sha256: String

        fileprivate var isValid: Bool {
            (1...diskImageLimit).contains(bytes) && sha256.utf8.count == 64
                && sha256.utf8.allSatisfy(ReleaseUpdatePackage.isLowercaseHexDigit)
        }

        func verify(_ file: URL) throws {
            do {
                guard try ReleaseUpdatePackage.digest(file, expectedBytes: bytes) == sha256 else {
                    throw VerificationError.invalidDiskImage
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw VerificationError.invalidDiskImage
            }
        }
    }

    enum VerificationError: Error { case invalidManifest, invalidDiskImage, invalidInstalledApp }

    private struct Envelope: Decodable { let manifest: Data; let signature: Data }

    let format: Int
    let version: String
    let build: Int
    let dmg: Asset

    static func diskImageName(assetStem: String, releaseTag: String) -> String? {
        guard isNameComponent(assetStem), releaseTag.hasPrefix("v") else { return nil }
        let version = String(releaseTag.dropFirst())
        guard AppVersion(releaseVersion: version) != nil else { return nil }
        return "\(assetStem)-\(version)-macos-universal.dmg"
    }

    static func verified(_ data: Data, key: SecKey, releaseTag: String, installed: Identity) throws -> Self {
        guard Int64(data.count) <= manifestLimit,
              let envelope = try? JSONDecoder().decode(Envelope.self, from: data),
              SecKeyVerifySignature(key, .rsaSignatureMessagePKCS1v15SHA256,
                                    envelope.manifest as CFData, envelope.signature as CFData, nil),
              let package = try? JSONDecoder().decode(Self.self, from: envelope.manifest),
              package.format == 1, releaseTag == "v" + package.version,
              let updateVersion = AppVersion(releaseVersion: package.version),
              let installedVersion = AppVersion(releaseVersion: installed.version),
              updateVersion > installedVersion, package.build > installed.build, package.dmg.isValid else {
            throw VerificationError.invalidManifest
        }
        return package
    }

    // Pin the release certificate independently of local Keychain trust settings.
    static func signingKey(at app: URL, bundleIdentifier: String, certificateSHA1: String,
                           certificateSHA256: String) throws -> SecKey {
        let fingerprint = certificateSHA1.lowercased()
        guard isNameComponent(bundleIdentifier), fingerprint.utf8.count == 40,
              fingerprint.utf8.allSatisfy(isLowercaseHexDigit) else {
            throw VerificationError.invalidInstalledApp
        }
        let rule = "identifier \"\(bundleIdentifier)\" and certificate leaf = H\"\(fingerprint)\""
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        var code: SecStaticCode?, requirement: SecRequirement?, details: CFDictionary?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess, let requirement,
              SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &details) == errSecSuccess,
              let information = details as? [String: Any],
              let certificate = (information[kSecCodeInfoCertificates as String] as? [SecCertificate])?.first,
              hex(SHA256.hash(data: SecCertificateCopyData(certificate) as Data)) == certificateSHA256.lowercased(),
              let key = SecCertificateCopyKey(certificate) else { throw VerificationError.invalidInstalledApp }
        return key
    }

    static func isNameComponent(_ value: String) -> Bool {
        !value.isEmpty && value != "." && value != ".." && value.utf8.allSatisfy { byte in
            (48...57).contains(byte) || (65...90).contains(byte) || (97...122).contains(byte) || [45, 46, 95].contains(byte)
        }
    }

    private static func digest(_ file: URL, expectedBytes: Int64) throws -> String {
        let descriptor = open(file.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { throw VerificationError.invalidDiskImage }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size == expectedBytes else {
            throw VerificationError.invalidDiskImage
        }
        var hash = SHA256()
        var bytes: Int64 = 0
        while let chunk = try handle.read(upToCount: 64 * 1024), !chunk.isEmpty {
            try Task.checkCancellation()
            bytes += Int64(chunk.count)
            guard bytes <= expectedBytes else { throw VerificationError.invalidDiskImage }
            hash.update(data: chunk)
        }
        guard bytes == expectedBytes else { throw VerificationError.invalidDiskImage }
        return hex(hash.finalize())
    }

    private static func hex(_ bytes: some Sequence<UInt8>) -> String {
        bytes.map { String(format: "%02x", $0) }.joined()
    }
}
