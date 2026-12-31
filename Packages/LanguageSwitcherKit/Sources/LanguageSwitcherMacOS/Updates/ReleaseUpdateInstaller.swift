// SPDX-FileCopyrightText: 2026 Vitalik Makhnev
// SPDX-License-Identifier: MIT AND LicenseRef-Commons-Clause-1.0

import AppKit
import Combine
import Foundation

public struct ReleaseUpdateDestination: Sendable {
    public let url: URL
    public let moveToTrashAfterUpdate: Bool

    public init(url: URL, moveToTrashAfterUpdate: Bool) {
        self.url = url
        self.moveToTrashAfterUpdate = moveToTrashAfterUpdate
    }
}

@MainActor
public final class ReleaseUpdateInstaller: ObservableObject {
    public typealias ChooseDestination = @MainActor (String) async -> ReleaseUpdateDestination?

    public enum Failure: Equatable {
        case verification, download, saveDiskImage
    }

    public enum State: Equatable {
        case idle
        case downloading(AvailableRelease)
        case choosingDestination(AvailableRelease)
        case failed(AvailableRelease, Failure)

        public var activeRelease: AvailableRelease? {
            switch self {
            case let .downloading(release), let .choosingDestination(release): release
            case .idle, .failed: nil
            }
        }
    }

    @Published public private(set) var state: State = .idle
    private let save: (AvailableRelease, ChooseDestination) async throws -> URL?
    private let reveal: (URL) -> Void
    private let quit: () -> Void
    private let cleanUp: () -> Void
    private var task: Task<Void, Never>?

    public convenience init(repositoryURL: URL, assetStem: String, bundleIdentifier: String,
                            certificateSHA1: String, certificateSHA256: String, installedBundle: Bundle = .main,
                            quit: @escaping () -> Void) {
        let download = ReleaseUpdateDownload(repositoryURL: repositoryURL, assetStem: assetStem,
                                             bundleIdentifier: bundleIdentifier, certificateSHA1: certificateSHA1,
                                             certificateSHA256: certificateSHA256, installedBundle: installedBundle)
        self.init(save: download.save, reveal: { NSWorkspace.shared.activateFileViewerSelecting([$0]) },
                  quit: quit, cleanUp: {
                      ReleaseUpdateImageCleanup.start(bundle: installedBundle, identifier: bundleIdentifier)
                  })
    }

    init(save: @escaping (AvailableRelease, ChooseDestination) async throws -> URL?,
         reveal: @escaping (URL) -> Void, quit: @escaping () -> Void, cleanUp: @escaping () -> Void = {}) {
        self.save = save
        self.reveal = reveal
        self.quit = quit
        self.cleanUp = cleanUp
    }

    public func cleanUpInstalledImage() {
        cleanUp()
    }

    @discardableResult
    public func install(_ release: AvailableRelease, chooseDestination: @escaping ChooseDestination) -> Bool {
        guard release.canInstall, task == nil else { return false }
        task = Task { [weak self, save] in
            let destination: URL?
            do {
                try Task.checkCancellation()
                destination = try await save(release) { name in
                    guard self != nil, !Task.isCancelled else { return nil }
                    self?.state = .choosingDestination(release)
                    return await chooseDestination(name)
                }
            } catch {
                if Task.isCancelled || error is CancellationError {
                    self?.finish(.idle)
                } else {
                    let reason: Failure
                    switch error {
                    case is ReleaseUpdatePackage.VerificationError: reason = .verification
                    case is ReleaseUpdateDownload.SaveError: reason = .saveDiskImage
                    default: reason = .download
                    }
                    self?.finish(.failed(release, reason))
                }
                return
            }
            guard let self, !Task.isCancelled, let destination else {
                self?.finish(.idle)
                return
            }
            self.reveal(destination)
            self.finish(.idle)
            self.quit()
        }
        state = .downloading(release)
        return true
    }

    public func clearFailure() {
        if case .failed = state { state = .idle }
    }

    public func cancel() {
        task?.cancel()
    }

    private func finish(_ state: State) {
        self.state = state
        task = nil
    }

    deinit {
        task?.cancel()
    }
}
