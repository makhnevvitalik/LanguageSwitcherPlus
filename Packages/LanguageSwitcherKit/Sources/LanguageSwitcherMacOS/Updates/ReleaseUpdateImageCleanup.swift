// SPDX-FileCopyrightText: 2026 Vitalik Makhnev
// SPDX-License-Identifier: MIT AND LicenseRef-Commons-Clause-1.0

import Darwin
import Foundation

enum ReleaseUpdateImageCleanup {
    private static let key = "pendingUpdateImageCleanup"

    static func start(bundle: Bundle, identifier: String) {
        guard let installed = ReleaseUpdatePackage.Identity(bundle: bundle, identifier: identifier),
              isInstalled(at: bundle.bundleURL) else { return }
        Task.detached(priority: .utility) {
            run(installed: installed)
        }
    }

    static func isInstalled(at app: URL) -> Bool {
        let path = app.resolvingSymlinksInPath().path
        let locations = FileManager.default.urls(for: .applicationDirectory, in: [.localDomainMask, .userDomainMask])
        return locations.contains { path.hasPrefix($0.resolvingSymlinksInPath().path + "/") }
    }

    struct Receipt: Codable {
        let target: ReleaseUpdatePackage.Identity
        let bookmark: Data
        private let path: String
        private let device: dev_t
        private let inode: ino_t
        private let asset: ReleaseUpdatePackage.Asset

        init?(file: URL, package: ReleaseUpdatePackage, bookmark: Data) {
            guard file.pathExtension.lowercased() == "dmg", let info = Self.fileInfo(file),
                  info.st_size == package.dmg.bytes else { return nil }
            self.bookmark = bookmark
            target = .init(version: package.version, build: package.build)
            path = file.standardizedFileURL.path
            device = info.st_dev
            inode = info.st_ino
            asset = package.dmg
        }

        private static func fileInfo(_ file: URL) -> stat? {
            var info = stat()
            guard lstat(file.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
                  info.st_uid == geteuid(), info.st_nlink == 1 else { return nil }
            return info
        }

        private func matches(_ file: URL) -> Bool {
            guard file.standardizedFileURL.path == path, let info = Self.fileInfo(file) else { return false }
            return info.st_dev == device && info.st_ino == inode && info.st_size == asset.bytes
        }

        private func verify(_ file: URL) throws {
            guard matches(file) else { throw ReleaseUpdatePackage.VerificationError.invalidDiskImage }
            try asset.verify(file)
            guard matches(file) else { throw ReleaseUpdatePackage.VerificationError.invalidDiskImage }
        }

        func cleanUp(file: URL, installed: ReleaseUpdatePackage.Identity, detach: (URL) throws -> Void,
                     trash: (URL) throws -> Void) throws {
            guard installed == target else { return }
            try verify(file)
            try detach(file)
            // Finder or another process may have changed the file during ejection.
            try verify(file)
            try trash(file)
        }
    }

    // Only the most recent successful save can request cleanup. A failed bookmark
    // must never turn a verified download into a failed installation.
    static func record(_ destination: ReleaseUpdateDestination, package: ReleaseUpdatePackage,
                       defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key)
        guard destination.moveToTrashAfterUpdate,
              let data = try? destination.url.bookmarkData(options: .withSecurityScope,
                                                          includingResourceValuesForKeys: nil, relativeTo: nil),
              let receipt = Receipt(file: destination.url, package: package, bookmark: data),
              let encoded = try? PropertyListEncoder().encode(receipt) else { return }
        defaults.set(encoded, forKey: key)
    }

    static func run(installed: ReleaseUpdatePackage.Identity, defaults: UserDefaults = .standard) {
        guard let data = defaults.data(forKey: key) else { return }
        var keepForRetry = false
        defer {
            if !keepForRetry, defaults.data(forKey: key) == data { defaults.removeObject(forKey: key) }
        }
        guard let receipt = try? PropertyListDecoder().decode(Receipt.self, from: data) else { return }
        guard receipt.target == installed else {
            keepForRetry = installed.build < receipt.target.build
            return
        }
        var stale = false
        guard let file = try? URL(resolvingBookmarkData: receipt.bookmark,
                                  options: [.withSecurityScope, .withoutUI, .withoutMounting],
                                  relativeTo: nil, bookmarkDataIsStale: &stale),
              !stale, file.startAccessingSecurityScopedResource() else { return }
        defer { file.stopAccessingSecurityScopedResource() }
        do {
            try receipt.cleanUp(file: file, installed: installed, detach: detachIfMounted) {
                try FileManager.default.trashItem(at: $0, resultingItemURL: nil)
            }
        } catch is ReleaseUpdatePackage.VerificationError {
            // The chosen file no longer matches. Discard its bookmark.
        } catch {
            // An image in use can be retried on the next launch. Never force ejection.
            keepForRetry = true
        }
    }

    static func mountPoint(for file: URL, info: Data) throws -> String? {
        let plist = try PropertyListSerialization.propertyList(from: info, format: nil)
        guard let images = (plist as? [String: Any])?["images"] as? [[String: Any]] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let path = file.resolvingSymlinksInPath().path
        var mount: String?
        for image in images {
            guard let source = image["image-path"] as? String else { throw CocoaError(.fileReadCorruptFile) }
            guard URL(fileURLWithPath: source).resolvingSymlinksInPath().path == path else { continue }
            guard mount == nil, let entities = image["system-entities"] as? [[String: Any]] else {
                throw CocoaError(.fileReadUnknown)
            }
            let points = entities.compactMap { $0["mount-point"] as? String }
            guard points.count == 1, points[0].hasPrefix("/Volumes/"),
                  URL(fileURLWithPath: points[0]).standardizedFileURL.deletingLastPathComponent().path == "/Volumes"
            else { throw CocoaError(.fileReadUnknown) }
            mount = points[0]
        }
        return mount
    }

    private static func detachIfMounted(_ file: URL) throws {
        if let mount = try mountPoint(for: file, info: hdiutil(["info", "-plist"])) {
            _ = try hdiutil(["detach", "-quiet", mount])
            guard try mountPoint(for: file, info: hdiutil(["info", "-plist"])) == nil else {
                throw CocoaError(.fileWriteUnknown)
            }
        }
    }

    private static func hdiutil(_ arguments: [String]) throws -> Data {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        task.arguments = arguments
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardInput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        try task.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else { throw CocoaError(.fileReadUnknown) }
        return data
    }
}
