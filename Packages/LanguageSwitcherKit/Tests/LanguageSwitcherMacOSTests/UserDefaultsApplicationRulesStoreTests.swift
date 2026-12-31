// SPDX-FileCopyrightText: 2026 Vitalik Makhnev
// SPDX-License-Identifier: MIT AND LicenseRef-Commons-Clause-1.0

import LanguageSwitcherApplication
import LanguageSwitcherMacOS
import XCTest

final class UserDefaultsApplicationRulesStoreTests: XCTestCase {
    func testRuleRoundTripAndRemoval() throws {
        let suite = "ApplicationRulesTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = UserDefaultsApplicationRulesStore(userDefaults: defaults)
        XCTAssertTrue(store.rules.isEmpty)
        var rule = ApplicationKeyboardRules()
        rule.command = false
        rule.enabled = false
        store.set(rule, for: "pid:123")
        store.set(rule, for: "")
        store.set(rule, for: "org.example.editor")
        let reopened = UserDefaultsApplicationRulesStore(userDefaults: defaults)
        XCTAssertEqual(reopened.rules, ["org.example.editor": rule])
        reopened.set(nil, for: "org.example.editor")
        XCTAssertTrue(UserDefaultsApplicationRulesStore(userDefaults: defaults).rules.isEmpty)
    }
}
