// SPDX-FileCopyrightText: 2026 Vitalik Makhnev
// SPDX-License-Identifier: MIT AND LicenseRef-Commons-Clause-1.0

import AppKit
import CoreServices
import LanguageSwitcherLocalization

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let languageStore = AppLanguageStore()
    private lazy var applicationCoordinator: ApplicationCoordinator = {
        let identity = AppCompositionRoot.identity
        let appController = AppCompositionRoot.makeAppController()
        return ApplicationCoordinator(
            identity: identity,
            appController: appController,
            exceptionsWindowController: AppCompositionRoot.makeExceptionsWindowController(appController: appController),
            ruleLabels: AppCompositionRoot.ruleLabels,
            languageStore: languageStore,
            updateChecker: AppCompositionRoot.makeReleaseChecker(identity: identity),
            makeUpdateInstaller: { quit in
                AppCompositionRoot.makeReleaseInstaller(identity: identity, quit: quit)
            }
        )
    }()

    func applicationDidFinishLaunching(_ notification: Notification) {
        let launchEvent = NSAppleEventManager.shared().currentAppleEvent
        let launchedAtLogin = launchEvent?.eventID == kAEOpenApplication
            && launchEvent?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue
                == keyAELaunchedAsLogInItem
        AppLocalization.configure(language: languageStore.selectedLanguage)
        applicationCoordinator.start(inBackground: launchedAtLogin)
    }

    func applicationShouldHandleReopen(
        _ sender: NSApplication,
        hasVisibleWindows flag: Bool
    ) -> Bool {
        applicationCoordinator.showSettings()
        return false
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        applicationCoordinator.applicationDidBecomeActive()
    }

    func applicationWillTerminate(_ notification: Notification) {
        applicationCoordinator.stop()
    }
}
