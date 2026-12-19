// SPDX-FileCopyrightText: 2026 Vitalik Makhnev
// SPDX-License-Identifier: MIT AND LicenseRef-Commons-Clause-1.0

@testable import LanguageSwitcherMacOS
import ServiceManagement
import XCTest

final class LaunchAtLoginTests: XCTestCase {
    func testPendingRegistrationCanBeCancelledBeforeApproval() {
        let pending = LaunchAtLogin.State(.requiresApproval)
        XCTAssertEqual(pending, .awaitingApproval)
        XCTAssertTrue(pending.isRequested)
        XCTAssertTrue(LaunchAtLogin.State(.enabled).isRequested)
        XCTAssertFalse(LaunchAtLogin.State(.notRegistered).isRequested)
        XCTAssertFalse(LaunchAtLogin.State(.notFound).isRequested)
    }
}
