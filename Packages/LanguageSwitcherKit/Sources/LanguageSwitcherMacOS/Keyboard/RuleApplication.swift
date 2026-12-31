// SPDX-FileCopyrightText: 2026 Vitalik Makhnev
// SPDX-License-Identifier: MIT AND LicenseRef-Commons-Clause-1.0

import AppKit

/// Only the bundle identifier is persisted. Resolve names and icons again after upgrades.
public struct RuleApplication: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let url: URL?

    public init(bundleID: String) {
        id = bundleID
        url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        name = url.map(Self.displayName) ?? bundleID
    }

    public init?(url: URL) {
        guard let id = Bundle(url: url)?.bundleIdentifier,
              !id.isEmpty, id != Bundle.main.bundleIdentifier else { return nil }
        self.id = id
        self.url = url
        name = Self.displayName(url)
    }

    private static func displayName(_ url: URL) -> String {
        let name = FileManager.default.displayName(atPath: url.path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    public static func installed() -> [RuleApplication] {
        let manager = FileManager.default
        let directories = manager.urls(for: .applicationDirectory, in: .allDomainsMask)
            + [URL(fileURLWithPath: "/System/Applications"), URL(fileURLWithPath: "/System/Applications/Utilities")]
        var apps: [String: RuleApplication] = [:]
        for directory in Set(directories) {
            guard !Task.isCancelled else { break }
            let urls = try? manager.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
            )
            for url in urls ?? [] where url.pathExtension == "app" {
                if let app = RuleApplication(url: url) { apps[app.id] = app }
            }
        }
        return Array(apps.values)
    }
}
