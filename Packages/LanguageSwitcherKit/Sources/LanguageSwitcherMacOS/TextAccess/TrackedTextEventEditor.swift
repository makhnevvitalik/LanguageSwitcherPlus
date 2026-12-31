// SPDX-FileCopyrightText: 2026 Vitalik Makhnev
// SPDX-License-Identifier: MIT AND LicenseRef-Commons-Clause-1.0

import Foundation
import LanguageSwitcherApplication
import LanguageSwitcherDomain

public final class TrackedTextEventEditor: TrackedTextReplacing {
    private let permission: any AccessibilityPermissionChecking
    private let buffer: TrackedTextBuffer
    private let contextTracker: InputContextTracker
    private let applicationProvider: any FrontmostApplicationProviding
    private let eventReplacer: any TrackedTextEventReplacing
    private var activeWriter: (any TextBeforeCursorWriting)?
    private let matchesTextBeforeCursor: ((String) -> Bool)?
    private let diagnostics: ((String) -> Void)?

    public convenience init(
        permissionController: AccessibilityPermissionController,
        buffer: TrackedTextBuffer,
        contextTracker: InputContextTracker,
        matchesTextBeforeCursor: ((String) -> Bool)? = nil,
        diagnostics: ((String) -> Void)? = nil
    ) {
        self.init(
            permission: permissionController,
            buffer: buffer,
            contextTracker: contextTracker,
            applicationProvider: FrontmostApplicationProvider(),
            eventReplacer: CGEventTextReplacer(contextTracker: contextTracker),
            matchesTextBeforeCursor: matchesTextBeforeCursor,
            diagnostics: diagnostics
        )
    }

    init(
        permission: any AccessibilityPermissionChecking,
        buffer: TrackedTextBuffer,
        contextTracker: InputContextTracker,
        applicationProvider: any FrontmostApplicationProviding,
        eventReplacer: any TrackedTextEventReplacing,
        matchesTextBeforeCursor: ((String) -> Bool)? = nil,
        diagnostics: ((String) -> Void)? = nil
    ) {
        self.permission = permission
        self.buffer = buffer
        self.contextTracker = contextTracker
        self.applicationProvider = applicationProvider
        self.eventReplacer = eventReplacer
        self.matchesTextBeforeCursor = matchesTextBeforeCursor
        self.diagnostics = diagnostics
    }

    public var isBusy: Bool { activeWriter != nil || eventReplacer.isBusy }

    @discardableResult
    public func replaceTrackedText(
        scope: TextConversionScope,
        transform: @escaping (String) -> TextTransformation?,
        completion: @escaping (TextReplacementResult) -> Void
    ) -> Bool {
        replaceTrackedText(scope: scope, using: nil, transform: transform, completion: completion)
    }

    /// A writer applies only to this operation. With no writer, use the standard keystroke path.
    @discardableResult
    public func replaceTrackedText(
        scope: TextConversionScope,
        using writer: (any TextBeforeCursorWriting)?,
        transform: (String) -> TextTransformation?,
        completion: @escaping (TextReplacementResult) -> Void
    ) -> Bool {
        guard !isBusy else { return false }
        let startedAt = ProcessInfo.processInfo.systemUptime
        guard permission.isAllowed,
              let applicationID = applicationProvider.applicationID else {
            record("request.unavailable")
            completion(.unavailable)
            return true
        }
        let contextGeneration = contextTracker.generation
        guard !buffer.hasAmbiguousBackspace(for: applicationID) else {
            record("snapshot.ambiguousBackspace app=\(applicationID)")
            completion(.contextChanged)
            return true
        }
        guard let snapshot = buffer.snapshot(for: applicationID) else {
            record("snapshot.missing app=\(applicationID) scope=\(scope)")
            completion(.noText)
            return true
        }
        record(
            "snapshot.ready app=\(applicationID) generation=\(snapshot.generation) "
                + "scope=\(scope) characters=\(snapshot.text.count) "
                + "text=\(String(reflecting: snapshot.text)) "
                + "elapsedMs=\(elapsedMilliseconds(since: startedAt))"
        )
        guard let slice = TrackedTextScopeResolver.resolve(
            text: snapshot.text,
            scope: scope
        ) else {
            record("scope.empty scope=\(scope)")
            completion(.noText)
            return true
        }
        guard let transformation = transform(slice.textToTransform) else {
            record("transform.noChange input=\(String(reflecting: slice.textToTransform))")
            completion(.unchanged)
            return true
        }
        let original = slice.textToTransform + slice.trailingText
        let transformed = transformation.text + slice.trailingText
        // Only the keystroke path needs to find a safe Backspace boundary.
        let unchangedPrefixCount = if writer != nil || original.unicodeScalars.count == slice.deletedCharacterCount {
            0
        } else {
            // Preserve an identical prefix so deleting the suffix never touches its composed characters.
            zip(original, transformed).prefix { before, after in
                before.unicodeScalars.elementsEqual(after.unicodeScalars)
            }.count
        }
        let deletedText = original.dropFirst(unchangedPrefixCount)
        let replacement = String(transformed.dropFirst(unchangedPrefixCount))
        let deletedCharacterCount = slice.deletedCharacterCount - unchangedPrefixCount
        // Some editors delete only part of a multi-scalar grapheme per Backspace.
        guard deletedCharacterCount > 0, writer != nil || deletedText.unicodeScalars.count == deletedCharacterCount else {
            record("replace.ambiguousDeletionBoundary")
            completion(.contextChanged)
            return true
        }
        let deletedInputs = Array(snapshot.inputs.suffix(deletedCharacterCount))
        let replacementInputs = makeReplacementInputs(
            text: replacement,
            replacing: deletedInputs
        )
        let completeInputs = snapshot.replacingSuffix(
            deleting: deletedCharacterCount,
            with: replacementInputs
        )
        record(
            "replace.ready deleteCharacters=\(deletedCharacterCount) "
                + "input=\(String(reflecting: deletedText)) "
                + "output=\(String(reflecting: replacement)) "
                + "elapsedMs=\(elapsedMilliseconds(since: startedAt))"
        )

        let isContextCurrent = { [weak self] in
            guard let self else { return false }
            return self.contextTracker.isCurrent(contextGeneration)
                && self.applicationProvider.applicationID == applicationID
                && self.buffer.isCurrent(snapshot)
        }
        // Recheck the input context after the potentially blocking read.
        guard matchesTextBeforeCursor?(original) != false, isContextCurrent() else {
            record("context.changed stage=beforeReplacement")
            completion(.contextChanged)
            return true
        }

        buffer.beginReplacement(of: snapshot)
        let finish: (Bool) -> Void = { [weak self] succeeded in
            guard let self else { return }
            let usedWriter = self.activeWriter != nil
            self.activeWriter = nil
            self.buffer.endReplacement(of: snapshot)
            guard isContextCurrent() else {
                if self.buffer.isCurrent(snapshot) { self.buffer.invalidate() }
                completion(.contextChanged)
                return
            }
            guard succeeded else {
                // An editor may have applied part of an unconfirmed replacement.
                if usedWriter { self.buffer.invalidate() }
                self.record("replace.send.failed")
                completion(.failed)
                return
            }
            guard self.buffer.commitReplacement(completeInputs, expected: snapshot) else {
                self.record("buffer.commit.failed")
                completion(.failed)
                return
            }
            self.record(
                "replace.posted buffer.commit.succeeded "
                    + "elapsedMs=\(self.elapsedMilliseconds(since: startedAt))"
            )
            completion(.replaced(transformation))
        }
        if let writer {
            activeWriter = writer
            writer.replaceTextBeforeCursor(
                original, with: transformed, isContextCurrent: isContextCurrent, completion: finish
            )
            return true
        }
        let accepted = eventReplacer.replaceSuffix(
            deleting: deletedCharacterCount, with: replacementInputs, completion: finish
        )
        if !accepted { buffer.endReplacement(of: snapshot) }
        return accepted
    }

    private func makeReplacementInputs(
        text: String,
        replacing original: [TrackedKeyInput]
    ) -> [TrackedKeyInput] {
        let characters = Array(text)
        guard characters.count == original.count else {
            return characters.map {
                TrackedKeyInput(character: $0, keyCode: 0, eventFlags: 0)
            }
        }
        return zip(characters, original).map { character, input in
            TrackedKeyInput(
                character: character,
                keyCode: input.keyCode,
                eventFlags: input.eventFlags
            )
        }
    }

    private func record(_ message: @autoclosure () -> String) {
        guard let diagnostics else { return }
        diagnostics(message())
    }

    private func elapsedMilliseconds(since startedAt: TimeInterval) -> Int {
        Int((ProcessInfo.processInfo.systemUptime - startedAt) * 1_000)
    }
}
