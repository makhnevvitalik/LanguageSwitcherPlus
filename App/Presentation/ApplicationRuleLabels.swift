// SPDX-FileCopyrightText: 2026 Vitalik Makhnev
// SPDX-License-Identifier: MIT AND LicenseRef-Commons-Clause-1.0

import LanguageSwitcherApplication

struct ApplicationRuleLabels {
    // An edition may display its default choice without marking it as a customization.
    var editionLabel: @MainActor (String) -> (subtitle: String, isCustom: Bool)? = { _ in nil }

    @MainActor func subtitle(for id: String, rule: ApplicationKeyboardRules) -> String {
        if rule.mode == .panelOnly { return localized("Menu only") }
        if let label = editionLabel(id) { return label.subtitle }
        return rule.mode == .custom ? localized("Custom settings") : localized("Default")
    }

    @MainActor func panelStatus(for id: String, name: String, rule: ApplicationKeyboardRules) -> String? {
        if rule.mode == .panelOnly { return localizedFormat("%@ — menu only", name) }
        guard rule.mode == .custom || editionLabel(id)?.isCustom == true else { return nil }
        return localizedFormat("Custom settings for %@", name)
    }
}
