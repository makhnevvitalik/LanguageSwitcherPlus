// SPDX-FileCopyrightText: 2026 Vitalik Makhnev
// SPDX-License-Identifier: MIT AND LicenseRef-Commons-Clause-1.0

// Run against the same AppKit controls as the menu, without a keyboard monitor.
extension TextToolsMenuController {
    static func runSelectionTests() throws {
        let sources = ["en", "ru", "de"].map {
            InputSource(id: $0, displayName: $0, localeIdentifier: $0, supportsTextConversion: true)
        }
        var count = 1
        var busy = false
        var active = true
        var results: [String] = []
        let tools = TextToolsMenuController(
            isBusy: { busy }, isActionAvailable: { _ in true },
            conversionSources: { Array(sources.prefix(count)) },
            performAction: { action, target in results.append(target ?? action.identifier) },
            currentScope: { .lastWord }, setScope: { _ in }, configureShortcuts: { _ in },
            currentMultiPressInterval: { 0.3 }, setMultiPressInterval: { _ in },
            multiPressIntervalOptions: [0.3], defaultMultiPressInterval: 0.3
        )
        tools.canActOnSelection = { active }
        tools.onWillPerformAction = { results.append("close") }
        let host = NSHostingController(rootView: tools.content(isPanel: true).frame(width: 500))
        let window = NSWindow(contentViewController: host)
        defer { window.orderOut(nil) }
        host.view.layoutSubtreeIfNeeded()
        try TextShortcutEditorSheetController.require(!tools.convertButton.isEnabled,
            "With one supported layout, the hosted conversion button must be disabled")
        tools.changeCaseButton.menu?.performActionForItem(at: 1)
        try TextShortcutEditorSheetController.require(results.count == 2 && results.first == "close",
            "The case menu must still work with one supported layout")
        results.removeAll()
        count = 2
        tools.refresh()
        // The view is normally observed by PanelContent.
        host.rootView = tools.content(isPanel: true).frame(width: 500)
        host.view.layoutSubtreeIfNeeded()
        tools.convertButton.performClick(nil)
        try TextShortcutEditorSheetController.require(results == ["close", TextAction.convertToNextLayout.identifier],
            "Two layouts must close the panel and run automatic conversion")
        results.removeAll()
        count = 3
        tools.refresh()
        let menu = tools.convertMenu.menu!
        try TextShortcutEditorSheetController.require(
            menu.items.compactMap { $0.representedObject as? String } == ["de", "en", "ru"],
            "The explicit menu should list target names in alphabetical order")
        guard let index = menu.items.firstIndex(where: { $0.representedObject as? String == "ru" }) else {
            throw NSError(domain: "Missing Russian target", code: 1)
        }
        busy = true
        menu.performActionForItem(at: index)
        busy = false
        active = false
        menu.performActionForItem(at: index)
        active = true
        menu.performActionForItem(at: index)
        try TextShortcutEditorSheetController.require(results == ["close", "ru"],
            "Only the active, idle selection may receive the explicit target")
        print("PASS: text panel availability and selection commands")
    }
}
