// SPDX-FileCopyrightText: 2026 Vitalik Makhnev
// SPDX-License-Identifier: MIT AND LicenseRef-Commons-Clause-1.0

import AppKit
import SwiftUI
import Foundation
import LanguageSwitcherDomain

@MainActor
final class TextToolsMenuController: NSObject, NSMenuDelegate, ObservableObject {
    private let isBusy: () -> Bool
    private let isActionAvailable: (TextAction) -> Bool
    private let conversionSources: () -> [InputSource]
    private let performAction: (TextAction, String?) -> Void
    @Published private var sources: [InputSource] = []
    private let convertButton = NSButton()
    private let convertMenu = NSPopUpButton(frame: .zero, pullsDown: true)
    private let currentScope: () -> TextConversionScope
    private let setScope: (TextConversionScope) -> Void
    private let configureShortcuts: (NSButton) -> Void
    private let currentMultiPressInterval: () -> TimeInterval
    private let setMultiPressInterval: (TimeInterval) -> Void
    private let multiPressIntervalOptions: [TimeInterval]
    private let defaultMultiPressInterval: TimeInterval

    private let changeCaseButton = NSPopUpButton(frame: .zero, pullsDown: true)
    private let scopeButton = NSPopUpButton(frame: .zero, pullsDown: false)
    private let intervalButton = NSPopUpButton(frame: .zero, pullsDown: false)

    var onWillPerformAction: (() -> Void)?
    var canActOnSelection: () -> Bool = { false }
    private lazy var configureButton: NSButton = {
        let button = NSButton(title: localized("Configure…"), target: self, action: #selector(showShortcutSettings(_:)))
        AppStyle.configureCompactButton(button)
        return button
    }()

    func content(isPanel: Bool) -> some View {
        PanelCard(title: localized("Text actions"), symbol: "wand.and.stars") {
            if isPanel {
                PanelRow(title: localized("Selection")) {
                    HStack(spacing: MenuCardLayout.compactControlSpacing) {
                        if sources.count > 2 {
                            PanelNativeControl(view: convertMenu)
                        } else {
                            PanelNativeControl(view: convertButton).disabled(sources.count < 2)
                        }
                        PanelNativeControl(view: changeCaseButton)
                    }
                }
                if sources.count < 2 {
                    Text(localized("Select two supported layouts."))
                        .font(Font(AppStyle.Font.supportingText))
                        .foregroundStyle(Color(nsColor: AppStyle.Color.stateDetailText))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, AppStyle.Layout.cardInset)
                        .padding(.bottom, AppStyle.Layout.cardSpacing)
                }
            } else {
                PanelRow(title: localized("Selection"),
                    detail: localized("Select text in another app and use the menu bar icon to convert its layout or change its case. You can also use an assigned shortcut.")) {
                    EmptyView()
                }
            }
            Divider()
            PanelRow(title: localized("Apply shortcut to")) { PanelNativeControl(view: scopeButton) }
            Divider()
            PanelRow(title: localized("Shortcuts")) {
                PanelNativeControl(view: configureButton)
            }
            Divider()
            PanelRow(title: localized("Double-press interval"), detail: localized("Maximum pause between two presses")) {
                PanelNativeControl(view: intervalButton)
            }
        }
    }

    init(
        isBusy: @escaping () -> Bool,
        isActionAvailable: @escaping (TextAction) -> Bool,
        conversionSources: @escaping () -> [InputSource],
        performAction: @escaping (TextAction, String?) -> Void,
        currentScope: @escaping () -> TextConversionScope,
        setScope: @escaping (TextConversionScope) -> Void,
        configureShortcuts: @escaping (NSButton) -> Void,
        currentMultiPressInterval: @escaping () -> TimeInterval,
        setMultiPressInterval: @escaping (TimeInterval) -> Void,
        multiPressIntervalOptions: [TimeInterval],
        defaultMultiPressInterval: TimeInterval
    ) {
        self.isBusy = isBusy
        self.isActionAvailable = isActionAvailable
        self.conversionSources = conversionSources
        self.performAction = performAction
        self.currentScope = currentScope
        self.setScope = setScope
        self.configureShortcuts = configureShortcuts
        self.currentMultiPressInterval = currentMultiPressInterval
        self.setMultiPressInterval = setMultiPressInterval
        self.multiPressIntervalOptions = multiPressIntervalOptions
        self.defaultMultiPressInterval = defaultMultiPressInterval
        super.init()
        configureControls()
    }

    func refresh() {
        refreshConversionSources()
        scopeButton.selectItem(at: scopeButton.indexOfItem(withRepresentedObject: currentScope().rawValue))
        scopeButton.toolTip = scopeButton.selectedItem?.toolTip
        intervalButton.selectItem(at: intervalButton.indexOfItem(withRepresentedObject: currentMultiPressInterval()))
    }

    private func refreshConversionSources() {
        let available = conversionSources()
        guard available != sources else { return }
        sources = available
        guard available.count > 2 else { return }
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(withTitle: localized("Convert Layout"), action: nil, keyEquivalent: "")
        let automatic = menu.addItem(withTitle: localized("Automatically"), action: #selector(convert(_:)), keyEquivalent: "")
        automatic.target = self
        menu.addItem(.separator())
        let targets = available.sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
        for source in targets {
            let item = menu.addItem(withTitle: source.displayName, action: #selector(convert(_:)), keyEquivalent: "")
            item.representedObject = source.id
            item.target = self
        }
        convertMenu.menu = menu
    }

    @objc private func convert(_ sender: Any?) {
        let target = (sender as? NSMenuItem)?.representedObject as? String
        runSelectionAction(.convertToNextLayout, targetID: target)
    }

    private func configureControls() {
        convertButton.title = localized("Fix layout")
        convertButton.target = self
        convertButton.action = #selector(convert(_:))
        AppStyle.configureCompactButton(convertButton)
        MenuCardLayout.configurePopUpControl(convertMenu)
        convertMenu.setAccessibilityLabel(localized("Convert Layout"))
        MenuCardLayout.configurePopUpControl(changeCaseButton)
        changeCaseButton.toolTip = localized("Change the letter case of selected text.")
        changeCaseButton.target = self
        changeCaseButton.action = #selector(runCaseAction(_:))
        configureCaseMenu()

        MenuCardLayout.configurePopUpControl(scopeButton)
        scopeButton.setAccessibilityLabel(localized("Apply shortcut to"))
        scopeButton.target = self
        scopeButton.action = #selector(selectScope(_:))
        configureScopeOptions()

        MenuCardLayout.configurePopUpControl(intervalButton)
        intervalButton.target = self
        intervalButton.action = #selector(selectMultiPressInterval(_:))
        MenuCardLayout.configureTimeIntervalOptions(for: intervalButton,
            options: multiPressIntervalOptions, selectedValue: currentMultiPressInterval(),
            defaultValue: defaultMultiPressInterval)
        refresh()
    }

    private func configureScopeOptions() {
        for scope in TextConversionScope.allCases {
            let title: String
            let toolTip: String
            switch scope {
            case .typedText:
                title = localized("Typed text")
                toolTip = localized("If text is selected, the action applies to it; otherwise, to all tracked typed text.")
            case .lastWord:
                title = localized("Last word")
                toolTip = localized("If text is selected, the action applies to it; otherwise, to the most recently tracked word.")
            case .selectionOnly:
                title = localized("Selection")
                toolTip = localized("The action applies only to selected text.")
            }
            scopeButton.addItem(withTitle: title)
            scopeButton.lastItem?.representedObject = scope.rawValue
            scopeButton.lastItem?.toolTip = toolTip
        }
    }

    private func configureCaseMenu() {
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        menu.addItem(NSMenuItem(
            title: "\u{2002}" + localized("Change case"),
            action: nil,
            keyEquivalent: ""
        ))
        for caseAction in TextCaseAction.allCases {
            let action = TextAction.changeCase(caseAction)
            let item = NSMenuItem(
                title: action.title,
                action: #selector(runCaseAction(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = action.identifier
            menu.addItem(item)
        }
        changeCaseButton.menu = menu
    }

    func menuWillOpen(_ menu: NSMenu) {
        let canPerform = canActOnSelection() && !isBusy()
        for item in menu.items.dropFirst() {
            guard let identifier = item.representedObject as? String,
                  let action = TextAction(identifier: identifier) else { continue }
            item.isEnabled = canPerform && isActionAvailable(action)
        }
    }

    @objc private func runCaseAction(_ sender: Any?) {
        let item = sender as? NSMenuItem ?? changeCaseButton.selectedItem
        guard let identifier = item?.representedObject as? String,
              let action = TextAction(identifier: identifier) else { return }
        runSelectionAction(action, targetID: nil)
    }

    private func runSelectionAction(_ action: TextAction, targetID: String?) {
        guard canActOnSelection(), !isBusy(), isActionAvailable(action) else { return }
        onWillPerformAction?()
        performAction(action, targetID)
    }

    @objc private func selectScope(_ sender: NSPopUpButton) {
        guard let identifier = sender.selectedItem?.representedObject as? String,
              let scope = TextConversionScope(rawValue: identifier) else { return }
        setScope(scope)
        refresh()
    }

    @objc private func showShortcutSettings(_ sender: NSButton) {
        configureShortcuts(sender)
    }

    @objc private func selectMultiPressInterval(_ sender: NSPopUpButton) {
        guard let interval = sender.selectedItem?.representedObject as? TimeInterval else { return }
        setMultiPressInterval(interval)
        refresh()
    }
}
