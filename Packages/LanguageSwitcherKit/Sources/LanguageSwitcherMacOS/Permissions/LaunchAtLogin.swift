// SPDX-FileCopyrightText: 2026 Vitalik Makhnev
// SPDX-License-Identifier: MIT AND LicenseRef-Commons-Clause-1.0

import ServiceManagement

public enum LaunchAtLogin {
    public enum State {
        case disabled, awaitingApproval, enabled

        init(_ status: SMAppService.Status) {
            switch status {
            case .enabled: self = .enabled
            case .requiresApproval: self = .awaitingApproval
            case .notRegistered, .notFound: self = .disabled
            @unknown default: self = .disabled
            }
        }

        public var isRequested: Bool { self != .disabled }
    }

    public static var state: State { State(SMAppService.mainApp.status) }

    public static func setEnabled(_ enabled: Bool) throws {
        guard enabled != state.isRequested else { return }
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }

    public static func openSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
