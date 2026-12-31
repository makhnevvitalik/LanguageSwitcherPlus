// SPDX-FileCopyrightText: 2026 Vitalik Makhnev
// SPDX-License-Identifier: MIT AND LicenseRef-Commons-Clause-1.0

//
//  AboutWindowController.swift
//  LanguageSwitcher
//
//  Created by Vitalik Makhnev on 11.06.2026.
//

import AppKit
import Combine
import Foundation
import LanguageSwitcherEdition
import LanguageSwitcherMacOS
import UniformTypeIdentifiers

@MainActor
final class AboutWindowController: NSObject, NSWindowDelegate, NSOpenSavePanelDelegate {
    private enum ManualCheck {
        case idle
        case checking(UUID)
        case finished(ReleaseUpdateResult)

        var isChecking: Bool {
            if case .checking = self { return true }
            return false
        }
    }

    private struct Feedback {
        let text: String
        let color: NSColor
    }

    private let identity: AppIdentity
    private let updates: GitHubReleaseChecker
    private let installer: ReleaseUpdateInstaller
    private let openURL: (URL) -> Void
    private var updateObservation: AnyCancellable?
    private var installationObservation: AnyCancellable?
    private var aboutWindow: NSWindow?
    private var content: AboutContent?
    private var returnToSource: (() -> Void)?
    private var licensesWindowController: LicensesAcknowledgementsWindowController?
    private var manualCheck: ManualCheck = .idle
    private var displayedRelease: AvailableRelease?

    init(identity: AppIdentity, updates: GitHubReleaseChecker, installer: ReleaseUpdateInstaller,
         openURL: @escaping (URL) -> Void = { NSWorkspace.shared.open($0) }) {
        self.identity = identity
        self.updates = updates
        self.installer = installer
        self.openURL = openURL
        super.init()
        updateObservation = updates.$state.dropFirst().sink { [weak self] state in
            guard let self, case let .finished(result) = state else { return }
            if case .failure = result { return }
            if case let .finished(previous) = self.manualCheck, previous != result {
                self.manualCheck = .idle
            }
            self.refreshUpdateControls()
        }
        installationObservation = installer.$state.dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                if self.aboutWindow?.isVisible == true {
                    self.refreshUpdateControls()
                } else {
                    self.installer.clearFailure()
                }
            }
    }

    func showWindow(returningTo source: (() -> Void)? = nil) {
        if aboutWindow == nil {
            aboutWindow = makeAboutWindow()
        }
        if let source { returnToSource = source }
        refreshUpdateControls()

        NSApp.activate(ignoringOtherApps: true)
        if let aboutWindow {
            AppStyle.showWithoutInitialControlFocus(aboutWindow)
        }
    }

    func windowWillClose(_ notification: Notification) {
        manualCheck = .idle
        installer.cancel()
        installer.clearFailure()
        guard let returnToSource else { return }
        self.returnToSource = nil
        DispatchQueue.main.async { [weak self] in
            guard self?.aboutWindow?.isVisible == false else { return }
            returnToSource()
        }
    }

    private var copyrightText: String {
        (Bundle.main.object(forInfoDictionaryKey: "NSHumanReadableCopyright") as? String ?? "")
            .replacingOccurrences(of: "Copyright ", with: "")
    }

    private func makeAboutWindow() -> NSWindow {
        let updateButton = NSButton(title: localized("Check for Updates"), target: self,
                                    action: #selector(updateButtonPressed))
        let releaseButton = NSButton(title: "", target: self, action: #selector(openRelease))
        let installButton = NSButton(title: "", target: self, action: #selector(installUpdate))
        let licensesButton = NSButton(title: localized("Licenses…"), target: self, action: #selector(showLicenses))
        let content = AboutContent(name: identity.productName, icon: NSApp.applicationIconImage,
            tagline: localized("Switch keyboard layouts and fix text typed in the wrong layout or case."),
            copyright: copyrightText, updateButton: updateButton, releaseButton: releaseButton,
            installButton: installButton, gitHubButton: NSButton(title: "GitHub ↗", target: self, action: #selector(openGitHub)),
            licensesButton: licensesButton)
        self.content = content

        let window = AppStyle.InformationWindow(
            contentRect: NSRect(x: 0, y: 0, width: AppStyle.AboutLayout.width, height: 1),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = localizedFormat("About %@", identity.productName)
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = content.view
        AppStyle.sizeAboutWindow(window, to: content.contentStack)
        window.center()

        return window
    }

    @objc private func openGitHub() {
        returnToSource = nil
        aboutWindow?.close()
        openURL(identity.repositoryURL)
    }

    @objc private func showLicenses() {
        if licensesWindowController == nil {
            licensesWindowController = LicensesAcknowledgementsWindowController(identity: identity)
        }
        licensesWindowController?.showWindow()
    }

    @objc private func updateButtonPressed() {
        guard !manualCheck.isChecking, installer.state.activeRelease == nil else { return }
        let request = UUID()
        manualCheck = .checking(request)
        installer.clearFailure()
        refreshUpdateControls()
        updates.check { [weak self] result in
            guard let self, case let .checking(activeRequest) = self.manualCheck, activeRequest == request else { return }
            self.manualCheck = .finished(result)
            self.refreshUpdateControls()
        }
    }

    @objc private func installUpdate() {
        guard let release = displayedRelease, installer.install(release, chooseDestination: { [weak self] name in
            await self?.chooseUpdateDestination(named: name)
        }) else { return }
        manualCheck = .idle
        refreshUpdateControls()
    }

    private func chooseUpdateDestination(named name: String) async -> ReleaseUpdateDestination? {
        guard let aboutWindow, aboutWindow.isVisible, !Task.isCancelled else { return nil }
        let panel = NSSavePanel()
        panel.delegate = self
        panel.title = localized("Save Update")
        panel.prompt = localized("Save")
        panel.allowedContentTypes = [.diskImage]
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        panel.nameFieldStringValue = name
        let cleanup = NSButton(checkboxWithTitle: localized("Move the DMG to the Trash after updating"),
                               target: nil, action: nil)
        cleanup.sizeToFit()
        panel.accessoryView = cleanup
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard !Task.isCancelled else { continuation.resume(returning: nil); return }
                panel.beginSheetModal(for: aboutWindow) { response in
                    guard response == .OK, let url = panel.url else {
                        continuation.resume(returning: nil)
                        return
                    }
                    continuation.resume(returning: .init(url: url, moveToTrashAfterUpdate: cleanup.state == .on))
                }
            }
        } onCancel: {
            Task { @MainActor in panel.cancel(nil) }
        }
    }

    func panel(_ sender: Any, validate url: URL) throws {
        guard !FileManager.default.fileExists(atPath: url.path) else {
            throw CocoaError(.fileWriteFileExists, userInfo: [
                NSLocalizedDescriptionKey: localized("A file with this name already exists. Choose a different name.")
            ])
        }
    }

    @objc private func openRelease() {
        guard let release = displayedRelease else { return }
        openURL(release.url)
    }

    private func refreshUpdateControls() {
        guard let content else { return }
        let activeRelease = installer.state.activeRelease
        let release = activeRelease ?? updates.availableRelease
        displayedRelease = release

        let releaseTitle = release.map { localizedFormat("%@ is available", $0.tag) }
        content.releaseButton.title = releaseTitle.map { $0 + " ↗" } ?? ""
        content.releaseButton.toolTip = releaseTitle
        content.releaseButton.setAccessibilityLabel(releaseTitle)
        content.releaseButton.setAccessibilityHelp(localized("View Release"))

        let canInstall = release?.canInstall == true
        content.updateButton.title = localized(manualCheck.isChecking ? "Checking…" : "Check for Updates")
        content.updateButton.keyEquivalent = canInstall || manualCheck.isChecking ? "" : "\r"
        // Keep the initiating button in the key-view loop while its action is in progress.
        content.updateButton.isEnabled = activeRelease == nil
        show(manualFeedback, in: content.statusLabel)

        content.installButton.isHidden = !canInstall
        content.installButton.isEnabled = canInstall
        let installTitle: String
        switch installer.state {
        case .downloading: installTitle = "Downloading…"
        case .choosingDestination: installTitle = "Saving…"
        case .idle, .failed: installTitle = "Download Update…"
        }
        content.installButton.title = localized(installTitle)
        let feedback = installationFeedback(canInstall: canInstall)
        show(feedback, in: content.installationLabel)
        content.showRelease(release != nil, showingFeedback: feedback != nil)

        if let aboutWindow {
            AppStyle.sizeAboutWindow(aboutWindow, to: content.contentStack)
        }
    }

    private func show(_ feedback: Feedback?, in label: NSTextField) {
        label.stringValue = feedback?.text ?? ""
        label.toolTip = feedback?.text
        label.textColor = feedback?.color ?? .secondaryLabelColor
        label.isHidden = feedback == nil
    }

    private func installationFeedback(canInstall: Bool) -> Feedback? {
        if case let .failed(release, failure) = installer.state {
            let message: String
            switch failure {
            case .verification: message = localizedFormat("Could not verify the update to version %@.", release.tag)
            case .download: message = localizedFormat("Could not download version %@.", release.tag)
            case .saveDiskImage:
                message = localizedFormat("Could not save the disk image for version %@. Try a different file name or folder.",
                                          release.tag)
            }
            return Feedback(text: message, color: AppStyle.Color.error)
        }
        guard canInstall else { return nil }
        return Feedback(
            text: localized("After you save the DMG file, Language Switcher will quit. Open this file in Finder and follow the instructions."),
            color: AppStyle.Color.stateDetailText
        )
    }

    private var manualFeedback: Feedback? {
        switch manualCheck {
        case .finished(.upToDate):
            return Feedback(text: localized("You’re up to date."), color: AppStyle.Color.success)
        case .finished(.notPublished):
            return Feedback(text: localized("The repository or a public release has not been published yet."),
                            color: .secondaryLabelColor)
        case let .finished(.failure(failure)):
            return Feedback(text: updateFailureText(failure), color: AppStyle.Color.error)
        case .idle, .checking, .finished(.updateAvailable):
            return nil
        }
    }

    private func updateFailureText(_ failure: ReleaseUpdateFailure) -> String {
        switch failure {
        case .network:
            return localized("Could not contact GitHub. Please try again.")
        case .invalidResponse:
            return localized("GitHub returned an invalid response.")
        case .invalidRelease:
            return localized("GitHub returned invalid update information.")
        case .currentVersion:
            return localized("Could not determine the installed app version.")
        case .rateLimited:
            return localized("GitHub’s request limit was reached. Please try again later.")
        case let .http(status):
            return localizedFormat("GitHub returned HTTP %d.", status)
        }
    }
}

@MainActor
private final class LicensesAcknowledgementsWindowController: NSObject, NSWindowDelegate {
    private struct Document {
        let title: String
        let text: String
        let format: LicenseDocumentRenderer.Format
    }

    private let identity: AppIdentity
    private var window: NSWindow?
    private let textView = NSTextView()
    private var documents: [Document] = []

    init(identity: AppIdentity) {
        self.identity = identity
        super.init()
    }

    func showWindow() {
        if window == nil {
            window = makeWindow()
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func makeWindow() -> NSWindow {
        documents = loadDocuments()

        let contentView = NSView()
        let documentPicker = NSPopUpButton(frame: .zero, pullsDown: false)
        documentPicker.addItems(withTitles: documents.map(\.title))
        documentPicker.font = AppStyle.Font.controlLabel
        documentPicker.target = self
        documentPicker.action = #selector(selectDocument(_:))

        let heading = NSTextField(labelWithString: localized("Licenses & Acknowledgements"))
        heading.font = AppStyle.Font.windowTitle

        let intro = NSTextField(
            wrappingLabelWithString: localized("Language Switcher materials and bundled language data are covered by separate license terms.")
        )
        intro.font = AppStyle.Font.body
        intro.textColor = .secondaryLabelColor

        let header = NSStackView(views: [heading, intro, documentPicker])
        header.orientation = .vertical
        header.alignment = .leading
        header.spacing = 7
        header.setCustomSpacing(14, after: intro)
        header.translatesAutoresizingMaskIntoConstraints = false

        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.font = AppStyle.Font.body
        textView.textContainerInset = NSSize(width: 10, height: 10)
        textView.isAutomaticLinkDetectionEnabled = true
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(
            width: 0,
            height: CGFloat.greatestFiniteMagnitude
        )

        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .bezelBorder
        scrollView.documentView = textView
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(header)
        contentView.addSubview(scrollView)
        NSLayoutConstraint.activate([
            header.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: AppStyle.Layout.windowInset),
            header.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -AppStyle.Layout.windowInset),
            header.topAnchor.constraint(equalTo: contentView.topAnchor, constant: AppStyle.Layout.windowTopInset),
            documentPicker.widthAnchor.constraint(greaterThanOrEqualToConstant: 220),
            scrollView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: AppStyle.Layout.windowInset),
            scrollView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -AppStyle.Layout.windowInset),
            scrollView.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 16),
            scrollView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -AppStyle.Layout.windowTopInset)
        ])

        showDocument(at: 0)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 650, height: 520),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = localized("Licenses & Acknowledgements")
        window.minSize = NSSize(width: 520, height: 380)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = contentView
        window.center()
        return window
    }

    @objc private func selectDocument(_ sender: NSPopUpButton) {
        showDocument(at: sender.indexOfSelectedItem)
    }

    private func showDocument(at index: Int) {
        guard documents.indices.contains(index) else { return }
        let document = documents[index]
        textView.textStorage?.setAttributedString(
            LicenseDocumentRenderer.render(document.text, format: document.format)
        )
        textView.scrollToBeginningOfDocument(nil)
    }

    private func loadDocuments() -> [Document] {
        var result = [
            Document(
                title: localizedFormat("License for %@", identity.productName),
                text: resourceText(named: "LICENSE")
                    ?? localizedFormat("The %@ license is unavailable.", identity.productName),
                format: .plainText
            ),
            Document(
                title: localized("Third-Party Materials & Notices"),
                text: resourceText(named: "THIRD_PARTY_NOTICES", extension: "md")
                    ?? localized("Third-party notices are unavailable."),
                format: .markdown
            )
        ]

        if let resourceBundle = lexiconResourceBundle() {
            if let attribution = resourceText(
                named: "ATTRIBUTION",
                extension: "md",
                bundle: resourceBundle
            ) {
                result.append(Document(title: localized("Frequency Data Attribution"), text: attribution, format: .markdown))
            }
            if let license = resourceText(
                named: "LICENSE-CC-BY-SA-4.0",
                extension: "txt",
                bundle: resourceBundle
            ) {
                result.append(Document(title: localized("CC BY-SA 4.0 Legal Code"), text: license, format: .plainText))
            }
        }
        return result
    }

    private func resourceText(
        named name: String,
        extension fileExtension: String? = nil,
        bundle: Bundle = .main
    ) -> String? {
        guard let url = bundle.url(forResource: name, withExtension: fileExtension) else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    private func lexiconResourceBundle() -> Bundle? {
        guard let url = Bundle.main.url(
            forResource: "LanguageSwitcherKit_LanguageSwitcherLexicon",
            withExtension: "bundle"
        ) else {
            return nil
        }
        return Bundle(url: url)
    }
}
