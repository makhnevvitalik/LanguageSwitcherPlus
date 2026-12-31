// SPDX-FileCopyrightText: 2026 Vitalik Makhnev
// SPDX-License-Identifier: MIT AND LicenseRef-Commons-Clause-1.0

/// Per-application limits on the shortcuts enabled in the global preferences.
public struct ApplicationKeyboardRules: Codable, Equatable, Sendable {
    public enum Mode: Sendable { case inherited, custom, panelOnly }

    public var enabled = true
    public var fn = true
    public var command = true
    public var textShortcuts = true

    public init() {}

    public var allowsFn: Bool { enabled && fn }
    public var allowsCommand: Bool { enabled && command }
    public var allowsTextShortcuts: Bool { enabled && textShortcuts }

    public var mode: Mode {
        if !allowsFn && !allowsCommand && !allowsTextShortcuts { return .panelOnly }
        return allowsFn && allowsCommand && allowsTextShortcuts ? .inherited : .custom
    }
}
