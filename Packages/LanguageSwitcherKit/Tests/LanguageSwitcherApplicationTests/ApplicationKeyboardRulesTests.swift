// SPDX-FileCopyrightText: 2026 Vitalik Makhnev
// SPDX-License-Identifier: MIT AND LicenseRef-Commons-Clause-1.0

import LanguageSwitcherApplication
import XCTest

final class ApplicationKeyboardRulesTests: XCTestCase {
    func testSwitchPreservesPerFunctionChoicesAndLimitsOnlyTheirOwnTriggers() {
        var rule = ApplicationKeyboardRules()
        XCTAssertEqual(rule.mode, .inherited)
        rule.command = false
        XCTAssertEqual(rule.mode, .custom)
        XCTAssertTrue(rule.allowsFn)
        XCTAssertTrue(rule.allowsTextShortcuts)
        rule.enabled = false
        XCTAssertEqual(rule.mode, .panelOnly)
        XCTAssertFalse(rule.allowsFn)
        XCTAssertFalse(rule.allowsTextShortcuts)
        rule.enabled = true
        XCTAssertTrue(rule.allowsFn)
        XCTAssertFalse(rule.allowsCommand)
        XCTAssertTrue(rule.allowsTextShortcuts)
        rule.fn = false
        rule.textShortcuts = false
        XCTAssertEqual(rule.mode, .panelOnly)
    }
}
