// SPDX-FileCopyrightText: 2026 Vitalik Makhnev
// SPDX-License-Identifier: MIT AND LicenseRef-Commons-Clause-1.0

import AppKit
import Combine
import Foundation

@MainActor
public final class ReleaseUpdateInstaller: ObservableObject {
    public enum Failure: Equatable {
        case verification, download, openDiskImage
    }

    public enum State: Equatable {
        case idle
        case downloading(AvailableRelease)
        case failed(AvailableRelease, Failure)
    }

    @Published public private(set) var state: State = .idle
    private let prepare: (AvailableRelease) async throws -> ReleaseUpdateDownload.DiskImage
    private let open: (URL) -> Bool
    private let quit: () -> Void
    private var task: Task<Void, Never>?

    public convenience init(repositoryURL: URL, assetStem: String, bundleIdentifier: String,
                            certificateSHA1: String, certificateSHA256: String, installedBundle: Bundle = .main,
                            quit: @escaping () -> Void) {
        let download = ReleaseUpdateDownload(repositoryURL: repositoryURL, assetStem: assetStem,
                                             bundleIdentifier: bundleIdentifier, certificateSHA1: certificateSHA1,
                                             certificateSHA256: certificateSHA256, installedBundle: installedBundle)
        self.init(prepare: download.prepare, open: { NSWorkspace.shared.open($0) }, quit: quit)
    }

    init(prepare: @escaping (AvailableRelease) async throws -> ReleaseUpdateDownload.DiskImage,
         open: @escaping (URL) -> Bool, quit: @escaping () -> Void) {
        self.prepare = prepare
        self.open = open
        self.quit = quit
    }

    @discardableResult
    public func install(_ release: AvailableRelease) -> Bool {
        guard release.canInstall, task == nil else { return false }
        task = Task { [weak self, prepare] in
            let image: ReleaseUpdateDownload.DiskImage
            do {
                try Task.checkCancellation()
                image = try await prepare(release)
            } catch {
                if Task.isCancelled || error is CancellationError {
                    self?.finish(.idle)
                } else {
                    let reason: Failure = error is ReleaseUpdatePackage.VerificationError ? .verification : .download
                    self?.finish(.failed(release, reason))
                }
                return
            }
            guard let self, !Task.isCancelled else {
                image.remove()
                self?.finish(.idle)
                return
            }
            guard self.open(image.url) else {
                image.remove()
                self.finish(.failed(release, .openDiskImage))
                return
            }
            // Launch Services needs the staged image after this process exits.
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
