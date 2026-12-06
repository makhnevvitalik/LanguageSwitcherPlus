// SPDX-FileCopyrightText: 2026 Vitalik Makhnev
// SPDX-License-Identifier: MIT AND LicenseRef-Commons-Clause-1.0

import AppKit

@MainActor
final class AboutContent {
    let view = NSView()
    let contentStack = NSStackView()
    let taglineLabel = NSTextField(wrappingLabelWithString: "")
    let statusLabel = NSTextField(wrappingLabelWithString: "")
    let installationLabel = NSTextField(wrappingLabelWithString: "")
    let updateButton: NSButton
    let releaseButton: NSButton
    let installButton: NSButton

    private let releaseCard = NSView()
    private let releaseRow = NSStackView()

    init(name: String, icon: NSImage, tagline: String, copyright: String,
         updateButton: NSButton, releaseButton: NSButton, installButton: NSButton,
         gitHubButton: NSButton, licensesButton: NSButton) {
        self.updateButton = updateButton
        self.releaseButton = releaseButton
        self.installButton = installButton
        let windowWidth = AppStyle.AboutLayout.width
        let contentWidth = windowWidth - 2 * AppStyle.Layout.windowInset
        let windowContent = self.view

        let iconSize = AppStyle.AboutLayout.iconSize
        let iconView = NSImageView(image: AppStyle.Icon.brandImage(icon,
            size: NSSize(width: iconSize, height: iconSize)))
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            iconView.widthAnchor.constraint(equalToConstant: AppStyle.AboutLayout.iconSize),
            iconView.heightAnchor.constraint(equalToConstant: AppStyle.AboutLayout.iconSize)
        ])

        let copyrightLabel = NSTextField(labelWithString: copyright)
        copyrightLabel.font = AppStyle.Font.metadata
        copyrightLabel.textColor = .secondaryLabelColor

        taglineLabel.stringValue = tagline
        taglineLabel.isSelectable = false
        taglineLabel.font = AppStyle.Font.body
        taglineLabel.textColor = .secondaryLabelColor
        taglineLabel.preferredMaxLayoutWidth = contentWidth
        taglineLabel.lineBreakMode = .byWordWrapping

        AppStyle.configureCompactButton(updateButton)
        updateButton.identifier = NSUserInterfaceItemIdentifier("AboutCheckForUpdates")
        updateButton.widthAnchor.constraint(equalToConstant: AppStyle.AboutLayout.updateButtonWidth).isActive = true

        gitHubButton.isBordered = false
        gitHubButton.contentTintColor = .linkColor
        gitHubButton.font = AppStyle.Font.secondaryAction

        licensesButton.isBordered = false
        licensesButton.contentTintColor = .linkColor
        licensesButton.font = AppStyle.Font.secondaryAction

        statusLabel.isSelectable = false
        statusLabel.identifier = NSUserInterfaceItemIdentifier("AboutUpdateStatus")
        statusLabel.font = AppStyle.Font.statusText
        statusLabel.preferredMaxLayoutWidth = contentWidth
        statusLabel.lineBreakMode = .byWordWrapping
        statusLabel.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true
        statusLabel.heightAnchor.constraint(greaterThanOrEqualToConstant: AppStyle.AboutLayout.statusHeight).isActive = true
        statusLabel.isHidden = true

        configureReleaseCard(width: contentWidth)

        let name = AppStyle.makeAboutIdentityView(
            name: name, availableWidth: contentWidth - iconSize - AppStyle.AboutLayout.headerSpacing
        )
        let header = NSStackView(views: [iconView, name])
        header.orientation = .horizontal
        header.alignment = .centerY
        header.spacing = AppStyle.AboutLayout.headerSpacing

        // Align the borderless button's title with the text labels above it.
        let licensesRow = NSView()
        licensesButton.translatesAutoresizingMaskIntoConstraints = false
        licensesRow.addSubview(licensesButton)
        NSLayoutConstraint.activate([
            licensesButton.leadingAnchor.constraint(equalTo: licensesRow.leadingAnchor, constant: -2),
            licensesButton.trailingAnchor.constraint(equalTo: licensesRow.trailingAnchor),
            licensesButton.topAnchor.constraint(equalTo: licensesRow.topAnchor),
            licensesButton.bottomAnchor.constraint(equalTo: licensesRow.bottomAnchor)
        ])
        let footerSpacer = NSView()
        footerSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let footer = NSStackView(views: [licensesRow, gitHubButton, footerSpacer, copyrightLabel])
        footer.orientation = .horizontal
        footer.alignment = .centerY
        footer.spacing = 8

        footer.setCustomSpacing(14, after: licensesRow)
        [header, taglineLabel, updateButton, statusLabel, releaseCard, footer].forEach(contentStack.addArrangedSubview)
        contentStack.orientation = .vertical
        contentStack.alignment = .leading
        contentStack.spacing = AppStyle.AboutLayout.contentSpacing
        contentStack.setCustomSpacing(12, after: taglineLabel)
        contentStack.setCustomSpacing(12, after: statusLabel)
        contentStack.setCustomSpacing(12, after: releaseCard)
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        windowContent.addSubview(contentStack)
        NSLayoutConstraint.activate([
            contentStack.leadingAnchor.constraint(equalTo: windowContent.leadingAnchor, constant: AppStyle.Layout.windowInset),
            contentStack.trailingAnchor.constraint(equalTo: windowContent.trailingAnchor, constant: -AppStyle.Layout.windowInset),
            contentStack.topAnchor.constraint(equalTo: windowContent.topAnchor, constant: AppStyle.Layout.windowTopInset),
            taglineLabel.widthAnchor.constraint(equalTo: contentStack.widthAnchor),
            footer.widthAnchor.constraint(equalTo: contentStack.widthAnchor),
            contentStack.bottomAnchor.constraint(lessThanOrEqualTo: windowContent.bottomAnchor, constant: -AppStyle.AboutLayout.bottomInset)
        ])
    }

    func showRelease(_ hasRelease: Bool, showingFeedback: Bool) {
        releaseCard.isHidden = !hasRelease && !showingFeedback
        releaseRow.isHidden = !hasRelease
        contentStack.setCustomSpacing(statusLabel.isHidden ? 12 : 6, after: updateButton)
    }

    private func configureReleaseCard(width: CGFloat) {
        let inset = AppStyle.AboutLayout.releaseCardInset
        let innerWidth = width - 2 * inset
        releaseButton.identifier = NSUserInterfaceItemIdentifier("AboutAvailableRelease")
        releaseButton.isBordered = false
        releaseButton.contentTintColor = .linkColor
        releaseButton.font = AppStyle.Font.statusText
        releaseButton.alignment = .left
        releaseButton.cell?.lineBreakMode = .byTruncatingTail
        releaseButton.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        releaseButton.heightAnchor.constraint(greaterThanOrEqualToConstant: AppStyle.AboutLayout.statusHeight).isActive = true

        AppStyle.configureCompactButton(installButton)
        installButton.bezelColor = AppStyle.Color.prominentAction
        installButton.identifier = NSUserInterfaceItemIdentifier("AboutInstallUpdate")
        installButton.widthAnchor.constraint(equalToConstant: AppStyle.AboutLayout.installButtonWidth).isActive = true

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        [releaseButton, spacer, installButton].forEach(releaseRow.addArrangedSubview)
        releaseRow.orientation = .horizontal
        releaseRow.alignment = .centerY
        releaseRow.spacing = 6

        installationLabel.identifier = NSUserInterfaceItemIdentifier("AboutInstallUpdateStatus")
        installationLabel.isSelectable = false
        installationLabel.font = AppStyle.Font.supportingText
        installationLabel.preferredMaxLayoutWidth = innerWidth
        installationLabel.lineBreakMode = .byWordWrapping
        let lineHeight = NSLayoutManager().defaultLineHeight(for: AppStyle.Font.supportingText)

        let cardContent = NSStackView(views: [releaseRow, installationLabel])
        cardContent.orientation = .vertical
        cardContent.alignment = .leading
        cardContent.spacing = AppStyle.AboutLayout.contentSpacing
        cardContent.translatesAutoresizingMaskIntoConstraints = false

        let outline = NSBox()
        outline.boxType = .custom
        outline.titlePosition = .noTitle
        outline.fillColor = AppStyle.Color.cardBackground
        outline.borderColor = .separatorColor
        outline.borderWidth = 1
        outline.cornerRadius = AppStyle.Layout.cardCornerRadius
        outline.translatesAutoresizingMaskIntoConstraints = false
        releaseCard.addSubview(outline)
        releaseCard.addSubview(cardContent)
        releaseCard.isHidden = true
        NSLayoutConstraint.activate([
            releaseCard.widthAnchor.constraint(equalToConstant: width),
            outline.leadingAnchor.constraint(equalTo: releaseCard.leadingAnchor),
            outline.trailingAnchor.constraint(equalTo: releaseCard.trailingAnchor),
            outline.topAnchor.constraint(equalTo: releaseCard.topAnchor),
            outline.bottomAnchor.constraint(equalTo: releaseCard.bottomAnchor),
            cardContent.leadingAnchor.constraint(equalTo: releaseCard.leadingAnchor, constant: inset),
            cardContent.trailingAnchor.constraint(equalTo: releaseCard.trailingAnchor, constant: -inset),
            cardContent.topAnchor.constraint(equalTo: releaseCard.topAnchor, constant: inset),
            cardContent.bottomAnchor.constraint(equalTo: releaseCard.bottomAnchor, constant: -inset),
            releaseRow.widthAnchor.constraint(equalTo: cardContent.widthAnchor),
            installationLabel.widthAnchor.constraint(equalTo: cardContent.widthAnchor),
            installationLabel.heightAnchor.constraint(greaterThanOrEqualToConstant: ceil(2 * lineHeight))
        ])
    }
}
