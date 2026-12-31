// SPDX-FileCopyrightText: 2026 Vitalik Makhnev
// SPDX-License-Identifier: MIT AND LicenseRef-Commons-Clause-1.0

import AppKit
import SwiftUI
import UniformTypeIdentifiers
import LanguageSwitcherApplication
import LanguageSwitcherMacOS

@MainActor
final class ApplicationExceptionsWindowController: NSObject, NSWindowDelegate {
    private let makeHost: (String?, NSWindow) -> NSViewController
    private var window: NSWindow?
    private var returnToSource: (() -> Void)?

    init<Rows: View>(
        rules: @escaping () -> [String: ApplicationKeyboardRules],
        save: @escaping (ApplicationKeyboardRules?, String) -> Void,
        ruleLabels: ApplicationRuleLabels = ApplicationRuleLabels(),
        @ViewBuilder additionalRows: @escaping (String) -> Rows = { _ in EmptyView() }
    ) {
        makeHost = { activeID, window in
            let availableHeight = (window.screen ?? NSScreen.main).map {
                window.contentRect(forFrameRect: $0.visibleFrame).height
            }
            return NSHostingController(rootView: ApplicationExceptionsView(
                rules: rules(), activeID: activeID, maximumHeight: availableHeight, save: save,
                done: { [weak window] in window?.performClose(nil) },
                ruleLabels: ruleLabels, additionalRows: additionalRows
            ))
        }
    }

    func showWindow(activeID: String?, returningTo source: (() -> Void)?) {
        if let source { returnToSource = source }
        if let window {
            window.makeKeyAndOrderFront(nil)
        } else {
            let window = AppStyle.SettingsWindow(
                contentRect: .zero,
                styleMask: [.titled, .closable], backing: .buffered, defer: false
            )
            let host = makeHost(activeID, window)
            window.contentViewController = host
            window.setContentSize(host.view.fittingSize)
            window.closesOnEscape = true
            window.title = localized("Exceptions")
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            self.window = window
            AppStyle.showWithoutInitialControlFocus(window)
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowDidResize(_ notification: Notification) {
        // SwiftUI keeps the top edge fixed when the selected app has more settings.
        guard let window, window.isVisible, let screen = window.screen,
              window.frame.minY < screen.visibleFrame.minY else { return }
        window.setFrameOrigin(NSPoint(x: window.frame.minX, y: screen.visibleFrame.minY))
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
        let restore = returnToSource
        returnToSource = nil
        DispatchQueue.main.async { [weak self] in
            guard self?.window == nil else { return }
            restore?()
        }
    }
}

@MainActor
struct ApplicationExceptionsView<Rows: View>: View {
    private let activeID: String?
    private let maximumHeight: CGFloat?
    private let save: (ApplicationKeyboardRules?, String) -> Void
    private let done: () -> Void
    private let ruleLabels: ApplicationRuleLabels
    private let additionalRows: (String) -> Rows
    @State private var applications: [RuleApplication]
    @State private var rules: [String: ApplicationKeyboardRules]
    @State private var selection: String?
    @State private var adding = false

    init(rules: [String: ApplicationKeyboardRules], activeID: String?, maximumHeight: CGFloat?,
         save: @escaping (ApplicationKeyboardRules?, String) -> Void, done: @escaping () -> Void,
         ruleLabels: ApplicationRuleLabels, additionalRows: @escaping (String) -> Rows) {
        self.activeID = activeID
        self.maximumHeight = maximumHeight
        self.save = save
        self.done = done
        self.ruleLabels = ruleLabels
        self.additionalRows = additionalRows
        let apps = rules.keys.map(RuleApplication.init(bundleID:)).sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        _applications = State(initialValue: apps)
        _rules = State(initialValue: rules)
        _selection = State(initialValue: apps.first { $0.id == activeID }?.id ?? apps.first?.id)
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 214)
            Divider()
            VStack(alignment: .leading, spacing: AppStyle.Layout.cardSpacing) {
                if let app = applications.first(where: { $0.id == selection }), let rule = rules[app.id] {
                    ScrollView {
                        VStack(alignment: .leading, spacing: AppStyle.Layout.cardSpacing) {
                            detail(app, rule: rule)
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .id(app.id)
                } else {
                    ContentUnavailableView(
                        localized("No exceptions yet"), systemImage: "macwindow",
                        description: Text(localized("Add an app to customize how Language Switcher handles keys."))
                    )
                    .frame(maxHeight: .infinity)
                }
                Spacer(minLength: 4)
                HStack {
                    if let selection {
                        Button { remove(selection) } label: {
                            Text(localized("Remove from exceptions")).font(Font(AppStyle.Font.controlLabel))
                        }
                    }
                    Spacer()
                    Button(action: done) {
                        Text(localized("Done")).font(Font(AppStyle.Font.controlLabel)).frame(minWidth: 58)
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(.horizontal, AppStyle.Layout.windowInset)
            .padding(.vertical, 16)
        }
        .controlSize(.small)
        .font(Font(AppStyle.Font.body))
        .frame(width: 690)
        .frame(minHeight: min(390, maximumHeight ?? 390), maxHeight: maximumHeight)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color(nsColor: .underPageBackgroundColor))
        .sheet(isPresented: $adding) {
            ApplicationPicker(activeID: activeID, excluded: Set(rules.keys), add: add)
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(localized("Applications"))
                .font(Font(AppStyle.Font.sectionTitle)).foregroundStyle(.secondary)
                .padding(.leading, 18)
            ScrollViewReader { reader in
                List(applications, selection: Binding(
                    get: { selection },
                    set: { if let id = $0 { selection = id } }
                )) { app in
                    HStack(spacing: 9) {
                        ApplicationIcon(app: app, size: 32)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.name).font(Font(AppStyle.Font.emphasizedBody))
                            if let rule = rules[app.id] {
                                Text(ruleLabels.subtitle(for: app.id, rule: rule))
                                    .font(Font(AppStyle.Font.supportingText))
                                    .foregroundStyle(selection == app.id ? Color.primary : Color(nsColor: AppStyle.Color.stateDetailText))
                            }
                        }
                        .lineLimit(1)
                    }
                    .help(app.name)
                    .padding(.vertical, 3)
                    .listRowSeparator(.hidden)
                    .tag(app.id)
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
                .onAppear { if let selection { reader.scrollTo(selection) } }
                .onChange(of: selection) { _, id in if let id { reader.scrollTo(id) } }
            }
            Button { adding = true } label: {
                Label(localized("Add…"), systemImage: "plus")
                    .font(Font(AppStyle.Font.controlLabel)).frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 10)
        }
        .padding(.vertical, 16)
        .background(.bar)
    }

    @ViewBuilder private func detail(_ app: RuleApplication, rule: ApplicationKeyboardRules) -> some View {
        HStack(spacing: AppStyle.Layout.headerItemSpacing) {
            ApplicationIcon(app: app, size: 40)
            Text(app.name).font(Font(AppStyle.Font.windowTitle)).lineLimit(1).help(app.name)
        }
        .padding(.bottom, 4)
        switchRow(app.id, \.enabled, localized("Handle key presses"),
                  detail: localized("Menu commands are always available."))
            .background(Color(nsColor: AppStyle.Color.cardBackground),
                        in: RoundedRectangle(cornerRadius: AppStyle.Layout.cardCornerRadius))
        PanelCard(title: localized("Keyboard switching"), symbol: "keyboard") {
            switchRow(app.id, \.fn, localized("Press Fn / Globe"))
            Divider()
            switchRow(app.id, \.command, localized("Press Command ⌘"))
        }
        .disabled(!rule.enabled)
        .foregroundStyle(rule.enabled ? Color.primary : Color.secondary)
        PanelCard(title: localized("Text actions"), symbol: "wand.and.stars") {
            switchRow(app.id, \.textShortcuts, localized("Keyboard shortcuts"),
                      detail: rule.enabled && !rule.textShortcuts
                        ? localizedFormat("%@ handles these shortcuts", app.name)
                        : localized("Layout conversion and case changes"))
                .disabled(!rule.enabled)
                .foregroundStyle(rule.enabled ? Color.primary : Color.secondary)
            // Panel actions stay available when keyboard processing is disabled.
            additionalRows(app.id)
        }
    }

    private func switchRow(_ id: String, _ key: WritableKeyPath<ApplicationKeyboardRules, Bool>,
                           _ title: String, detail: String? = nil) -> some View {
        let binding = Binding<Bool>(
            get: {
                guard let rule = rules[id] else { return false }
                return rule.enabled && rule[keyPath: key]
            },
            set: { value in
                guard var rule = rules[id] else { return }
                rule[keyPath: key] = value
                rules[id] = rule
                save(rule, id)
            }
        )
        return PanelRow(title: title, detail: detail) {
            Toggle(title, isOn: binding)
                .labelsHidden().toggleStyle(.switch).accessibilityLabel(title)
        }
    }

    private func add(_ app: RuleApplication) {
        if rules[app.id] == nil {
            let rule = ApplicationKeyboardRules()
            applications.append(app)
            applications.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            rules[app.id] = rule
            save(rule, app.id)
        }
        selection = app.id
        adding = false
    }

    private func remove(_ id: String) {
        applications.removeAll { $0.id == id }
        rules[id] = nil
        selection = applications.first?.id
        save(nil, id)
    }
}

private struct ApplicationIcon: View {
    let app: RuleApplication
    let size: CGFloat

    var body: some View {
        Group {
            if let url = app.url {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable()
            } else {
                Image(systemName: "app.dashed").resizable()
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

private struct ApplicationPicker: View {
    let activeID: String?
    let excluded: Set<String>
    let add: (RuleApplication) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var applications: [RuleApplication] = []
    @State private var choosingFile = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(localized("Add an app")).font(Font(AppStyle.Font.windowTitle))
            TextField(localized("Search"), text: $search)
            List {
                ForEach(applications.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }) { app in
                    Button { add(app) } label: {
                        HStack {
                            ApplicationIcon(app: app, size: 32)
                            Text(app.name).lineLimit(1)
                            Spacer()
                            if app.id == activeID {
                                Text(localized("Active app")).foregroundStyle(Color(nsColor: AppStyle.Color.stateDetailText))
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack {
                Button(localized("Other…")) { choosingFile = true }
                Spacer()
                Button(localized("Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .font(Font(AppStyle.Font.body))
        .padding(AppStyle.Layout.windowInset)
        .frame(width: 406, height: 398)
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.applicationBundle]) { result in
            guard let url = try? result.get() else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            if let app = RuleApplication(url: url) { add(app) }
        }
        .task {
            let running = NSWorkspace.shared.runningApplications
                .filter { $0.activationPolicy == .regular }
                .compactMap { $0.bundleURL.flatMap(RuleApplication.init(url:)) }
            let installed = await Task.detached(priority: .userInitiated) { RuleApplication.installed() }.value
            var seen = excluded
            applications = (running + installed).filter { seen.insert($0.id).inserted }.sorted {
                if $0.id == activeID { return true }
                if $1.id == activeID { return false }
                return $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
        }
    }
}
