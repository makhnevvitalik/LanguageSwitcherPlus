// SPDX-FileCopyrightText: 2026 Vitalik Makhnev
// SPDX-License-Identifier: MIT AND LicenseRef-Commons-Clause-1.0

import Foundation
import LanguageSwitcherApplication

public final class UserDefaultsApplicationRulesStore {
    private static let key = "keyboard.applicationRules"
    private let userDefaults: UserDefaults
    public private(set) var rules: [String: ApplicationKeyboardRules]

    public init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
        rules = userDefaults.data(forKey: Self.key).flatMap {
            try? PropertyListDecoder().decode([String: ApplicationKeyboardRules].self, from: $0)
        } ?? [:]
    }

    public func set(_ rule: ApplicationKeyboardRules?, for bundleID: String) {
        guard !bundleID.isEmpty, !bundleID.hasPrefix("pid:"), rules[bundleID] != rule else { return }
        var updated = rules
        updated[bundleID] = rule
        guard let data = try? PropertyListEncoder().encode(updated) else { return }
        userDefaults.set(data, forKey: Self.key)
        rules = updated
    }
}
