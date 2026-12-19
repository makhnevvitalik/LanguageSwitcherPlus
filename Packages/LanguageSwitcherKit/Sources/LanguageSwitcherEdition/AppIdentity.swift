// SPDX-FileCopyrightText: 2026 Vitalik Makhnev
// SPDX-License-Identifier: MIT AND LicenseRef-Commons-Clause-1.0

import Foundation

public struct AppIdentity: Equatable, Sendable {
    public let productName: String
    public let repositoryURL: URL
    public let latestReleaseURL: URL
    public let latestReleaseAPIURL: URL

    public init(
        productName: String,
        repositoryURL: URL,
        latestReleaseURL: URL,
        latestReleaseAPIURL: URL
    ) {
        self.productName = productName
        self.repositoryURL = repositoryURL
        self.latestReleaseURL = latestReleaseURL
        self.latestReleaseAPIURL = latestReleaseAPIURL
    }
}
