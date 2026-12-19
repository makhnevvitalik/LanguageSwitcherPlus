// SPDX-FileCopyrightText: 2026 Vitalik Makhnev
// SPDX-License-Identifier: MIT AND LicenseRef-Commons-Clause-1.0

import AppKit

public final class InputContextTracker {
    public private(set) var generation: UInt64 = 0
    private var activationObserver: NSObjectProtocol?

    public init() {
        // Selection actions from the menu can run without a keyboard monitor.
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.recordInteraction()
        }
    }

    deinit {
        if let activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)
        }
    }

    public func recordInteraction() {
        generation &+= 1
    }

    public func isCurrent(_ generation: UInt64) -> Bool {
        self.generation == generation
    }
}
