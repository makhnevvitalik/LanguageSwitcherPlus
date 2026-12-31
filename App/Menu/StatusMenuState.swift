// SPDX-FileCopyrightText: 2026 Vitalik Makhnev
// SPDX-License-Identifier: MIT AND LicenseRef-Commons-Clause-1.0

import AppKit
import LanguageSwitcherApplication
import LanguageSwitcherMacOS

struct StatusMenuState {
    let monitoringWarning: KeyboardMonitoringWarning?
    let launchAtLogin: LaunchAtLogin.State
    let applicationRules: [String: ApplicationKeyboardRules]

    @MainActor func ruleStatus(for app: NSRunningApplication?) -> String? {
        guard let id = app?.bundleIdentifier, let name = app?.localizedName,
              let rule = applicationRules[id] else { return nil }
        switch rule.mode {
        case .inherited: return nil
        case .custom: return localizedFormat("Custom settings for %@", name)
        case .panelOnly: return localizedFormat("Panel commands only for %@", name)
        }
    }

    @MainActor func updateLoginItem(_ item: NSMenuItem) {
        item.state = launchAtLogin == .enabled ? .on : .off
        let title = localized("Open at Login")
        let hint = launchAtLogin == .awaitingApproval ? localized("Waiting for macOS approval") : nil
        if #available(macOS 14.4, *) {
            item.title = title
            item.subtitle = hint
        } else {
            item.title = hint.map { "\(title) — \($0)" } ?? title
        }
    }
}

enum KeyboardMonitoringWarning: Equatable {
    case inputMonitoringPaused
    case textShortcutsNeedAccessibility
    case textShortcutInterceptionUnavailable

    @MainActor var title: String {
        switch self {
        case .inputMonitoringPaused:
            localized("Input Monitoring is paused")
        case .textShortcutsNeedAccessibility:
            localized("Letter and digit shortcuts need permission")
        case .textShortcutInterceptionUnavailable:
            localized("Letter and digit shortcuts are paused")
        }
    }

    @MainActor var buttonTitle: String {
        switch self {
        case .textShortcutsNeedAccessibility:
            localized("Open Accessibility")
        case .inputMonitoringPaused, .textShortcutInterceptionUnavailable:
            localized("Resume…")
        }
    }
}
