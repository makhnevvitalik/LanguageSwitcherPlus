// SPDX-FileCopyrightText: 2026 Vitalik Makhnev
// SPDX-License-Identifier: MIT AND LicenseRef-Commons-Clause-1.0

@testable import LanguageSwitcherMacOS
import LanguageSwitcherApplication
import LanguageSwitcherDomain
import XCTest

final class TrackedTextEventEditorTests: XCTestCase {
    func testWriterGetsExactLastWordAndCommitsOnlyAfterConfirmation() {
        let writer = PendingWriter()
        let fixture = Fixture(text: "first straße  ")
        let conversion = TextTransformation(text: "STRASSE", targetInputSourceID: "en")
        var result: TextReplacementResult?
        XCTAssertTrue(fixture.editor.replaceTrackedText(
            scope: .lastWord, using: writer, transform: { $0 == "straße" ? conversion : nil }, completion: { result = $0 }
        ))

        XCTAssertEqual(writer.original, "straße  ")
        XCTAssertEqual(writer.replacement, "STRASSE  ")
        XCTAssertEqual(writer.isCurrent?(), true)
        XCTAssertTrue(fixture.editor.isBusy)
        XCTAssertFalse(fixture.editor.replaceTrackedText(
            scope: .lastWord, transform: { _ in nil }, completion: { _ in XCTFail("Already busy") }
        ))
        XCTAssertNil(result)
        XCTAssertEqual(fixture.buffer.snapshot(for: "editor")?.text, "first straße  ")
        writer.finish?(true)
        XCTAssertEqual(result, .replaced(conversion))
        XCTAssertFalse(fixture.editor.isBusy)
        XCTAssertEqual(fixture.buffer.snapshot(for: "editor")?.text, "first STRASSE  ")
        XCTAssertTrue(fixture.eventReplacer.calls.isEmpty)
    }

    func testWriterGetsEntireTypedRangeEvenWhenBackspaceWouldSplitACharacter() {
        let writer = PendingWriter()
        let fixture = Fixture(text: "one 👩‍💻 two")
        var result: TextReplacementResult?
        XCTAssertTrue(fixture.editor.replaceTrackedText(
            scope: .typedText, using: writer, transform: { TextTransformation(text: $0.uppercased()) }, completion: { result = $0 }
        ))
        XCTAssertEqual(writer.original, "one 👩‍💻 two")
        XCTAssertEqual(writer.replacement, "ONE 👩‍💻 TWO")
        writer.finish?(true)
        XCTAssertEqual(result, .replaced(TextTransformation(text: "ONE 👩‍💻 TWO")))
        XCTAssertEqual(fixture.buffer.snapshot(for: "editor")?.text, "ONE 👩‍💻 TWO")
        XCTAssertTrue(fixture.eventReplacer.calls.isEmpty)
    }

    func testUnconfirmedWriteDoesNotRetryWithKeystrokesOrKeepStaleText() {
        let writer = PendingWriter()
        let fixture = Fixture(text: "one")
        var result: TextReplacementResult?
        XCTAssertTrue(fixture.editor.replaceTrackedText(
            scope: .typedText, using: writer, transform: { TextTransformation(text: $0.uppercased()) }, completion: { result = $0 }
        ))
        writer.finish?(false)
        XCTAssertEqual(result, .failed)
        XCTAssertFalse(fixture.editor.isBusy)
        XCTAssertNil(fixture.buffer.snapshot(for: "editor"))
        XCTAssertTrue(fixture.eventReplacer.calls.isEmpty)
    }

    func testWriterCannotCommitAfterTargetChangesOrOverwriteFreshTyping() {
        let writer = PendingWriter()
        let fixture = Fixture(text: "one")
        var result: TextReplacementResult?
        XCTAssertTrue(fixture.editor.replaceTrackedText(
            scope: .typedText, using: writer, transform: { TextTransformation(text: $0.uppercased()) }, completion: { result = $0 }
        ))
        fixture.applicationProvider.applicationID = "other"
        XCTAssertEqual(writer.isCurrent?(), false)
        fixture.applicationProvider.applicationID = "editor"
        fixture.contextTracker.recordInteraction()
        XCTAssertEqual(writer.isCurrent?(), false)
        fixture.buffer.recordPrintableText("x", applicationID: "editor")
        writer.finish?(true)
        XCTAssertEqual(result, .contextChanged)
        XCTAssertEqual(fixture.buffer.snapshot(for: "editor")?.text, "x")
        XCTAssertFalse(fixture.editor.isBusy)
    }

    func testFailedVerificationPreventsBothKindsOfWrite() {
        let writer = PendingWriter()
        let fixture = Fixture(text: "one  ") { _ in false }
        var result: TextReplacementResult?
        XCTAssertTrue(fixture.editor.replaceTrackedText(
            scope: .lastWord, using: writer, transform: { TextTransformation(text: $0.uppercased()) }, completion: { result = $0 }
        ))
        XCTAssertEqual(result, .contextChanged)
        XCTAssertNil(writer.original)
        XCTAssertTrue(fixture.eventReplacer.calls.isEmpty)
    }

    func testWriterOnlyAppliesToOneOperation() {
        let writer = PendingWriter()
        let fixture = Fixture(text: "word")
        var results: [TextReplacementResult] = []
        XCTAssertTrue(fixture.editor.replaceTrackedText(
            scope: .typedText, using: writer, transform: { _ in TextTransformation(text: "WORD") },
            completion: { results.append($0) }
        ))
        writer.finish?(true)
        XCTAssertTrue(fixture.editor.replaceTrackedText(
            scope: .typedText, transform: { TextTransformation(text: $0.lowercased()) },
            completion: { results.append($0) }
        ))
        XCTAssertEqual(fixture.eventReplacer.calls, [.init(deleteCount: 4, text: "word")])
        XCTAssertEqual(results, [.replaced(TextTransformation(text: "WORD")), .replaced(TextTransformation(text: "word"))])
    }

    func testVerifiesWholeReplacementIncludingTrailingWhitespaceBeforeDeleting() {
        for matches in [false, true] {
            let fixture = Fixture(text: "first word  ") { original in
                XCTAssertEqual(original, "word  ")
                return matches
            }
            var result: TextReplacementResult?
            XCTAssertTrue(fixture.editor.replaceTrackedText(
                scope: .lastWord,
                transform: { TextTransformation(text: $0.uppercased()) },
                completion: { result = $0 }
            ))
            XCTAssertEqual(result, matches ? .replaced(TextTransformation(text: "WORD")) : .contextChanged)
            XCTAssertEqual(fixture.eventReplacer.calls, matches ? [.init(deleteCount: 6, text: "WORD  ")] : [])
            XCTAssertEqual(fixture.buffer.snapshot(for: "editor")?.text, matches ? "first WORD  " : "first word  ")
        }
    }

    func testInteractionDuringVerificationCancelsReplacement() {
        var interact: (() -> Void)?
        let fixture = Fixture(text: "abc") { _ in
            interact?()
            return true
        }
        interact = { fixture.contextTracker.recordInteraction() }
        defer { interact = nil }
        var result: TextReplacementResult?
        XCTAssertTrue(fixture.editor.replaceTrackedText(
            scope: .typedText,
            transform: { TextTransformation(text: $0.uppercased()) },
            completion: { result = $0 }
        ))
        XCTAssertEqual(result, .contextChanged)
        XCTAssertTrue(fixture.eventReplacer.calls.isEmpty)
    }

    func testInterruptionDuringAndAfterPostingKeepsOnlyFreshTyping() {
        for afterAllPairs in [false, true] {
            let fixture = Fixture(text: "abc")
            var pending: [() -> Void] = []
            let sender = CGEventTextReplacer(
                contextTracker: fixture.contextTracker,
                frontmostPID: { 1 },
                post: { _, _ in },
                schedule: { pending.append($0) }
            )
            let editor = TrackedTextEventEditor(
                permission: fixture.permission, buffer: fixture.buffer,
                contextTracker: fixture.contextTracker, applicationProvider: fixture.applicationProvider,
                eventReplacer: sender
            )
            var result: TextReplacementResult?
            XCTAssertTrue(editor.replaceTrackedText(
                scope: .typedText,
                transform: { TextTransformation(text: $0.uppercased()) },
                completion: { result = $0 }
            ))
            let split = afterAllPairs ? pending.count - 1 : 5
            pending.prefix(split).forEach { $0() }
            fixture.contextTracker.recordInteraction()
            fixture.buffer.recordPrintableText("x", applicationID: "editor")
            pending.dropFirst(split).forEach { $0() }

            XCTAssertEqual(result, .contextChanged)
            XCTAssertEqual(fixture.buffer.snapshot(for: "editor")?.text, "x")
            XCTAssertFalse(editor.isBusy)
        }
    }

    func testAmbiguousBackspaceSkipsReplacementUntilFreshTyping() {
        let fixture = Fixture(text: "a")
        for event in ["क", "\u{094D}", "ष"] {
            fixture.buffer.recordPrintableText(event, applicationID: "editor")
        }
        var result: TextReplacementResult?
        func uppercase() {
            XCTAssertTrue(fixture.editor.replaceTrackedText(
                scope: .typedText,
                transform: { TextTransformation(text: $0.uppercased()) },
                completion: { result = $0 }
            ))
        }

        fixture.buffer.recordBackspace(applicationID: "editor")
        XCTAssertNil(fixture.buffer.snapshot(for: "editor"))
        uppercase()
        XCTAssertEqual(result, .contextChanged)
        XCTAssertTrue(fixture.eventReplacer.calls.isEmpty)

        fixture.buffer.recordBackspace(applicationID: "editor")
        uppercase()
        XCTAssertEqual(result, .contextChanged)
        XCTAssertTrue(fixture.eventReplacer.calls.isEmpty)

        fixture.buffer.recordPrintableText("new", applicationID: "editor")
        uppercase()
        XCTAssertEqual(result, .replaced(TextTransformation(text: "NEW")))
        XCTAssertEqual(fixture.eventReplacer.calls, [.init(deleteCount: 3, text: "NEW")])
    }

    func testReplacementDoesNotSendDeletionForMultiScalarGraphemes() {
        for (initial, finalInput) in [
            ("e", "\u{301}x"), ("xक्‍ष", "a"), ("Word👩‍💻", "hello"), ("hello\r", "\n")
        ] {
            let fixture = Fixture(text: initial)
            fixture.buffer.recordPrintableText(finalInput, applicationID: "editor")
            var result: TextReplacementResult?

            XCTAssertTrue(fixture.editor.replaceTrackedText(
                scope: .lastWord,
                transform: { TextTransformation(text: $0.uppercased()) },
                completion: { result = $0 }
            ))

            XCTAssertEqual(result, .contextChanged)
            XCTAssertTrue(fixture.eventReplacer.calls.isEmpty)
            XCTAssertEqual(fixture.buffer.snapshot(for: "editor")?.text, initial + finalInput)
        }
    }

    func testReplacementPreservesUnchangedMultiScalarPrefix() {
        for scope: TextConversionScope in [.typedText, .lastWord] {
            let fixture = Fixture(text: "👩‍💻hello")
            var result: TextReplacementResult?

            XCTAssertTrue(fixture.editor.replaceTrackedText(
                scope: scope,
                transform: { TextTransformation(text: $0.uppercased()) },
                completion: { result = $0 }
            ))

            XCTAssertEqual(result, .replaced(TextTransformation(text: "👩‍💻HELLO")))
            XCTAssertEqual(fixture.eventReplacer.calls, [.init(deleteCount: 5, text: "HELLO")])
            XCTAssertEqual(fixture.buffer.snapshot(for: "editor")?.text, "👩‍💻HELLO")
        }
    }

    func testLastWordCanBeReplacedAfterMultiScalarGraphemeOutsideDeletionRange() {
        let fixture = Fixture(text: "e\u{301} élève привет")
        var result: TextReplacementResult?

        XCTAssertTrue(fixture.editor.replaceTrackedText(
            scope: .lastWord,
            transform: { TextTransformation(text: $0.uppercased()) },
            completion: { result = $0 }
        ))

        XCTAssertEqual(result, .replaced(TextTransformation(text: "ПРИВЕТ")))
        XCTAssertEqual(fixture.eventReplacer.calls, [.init(deleteCount: 6, text: "ПРИВЕТ")])
        XCTAssertEqual(fixture.buffer.snapshot(for: "editor")?.text, "e\u{301} élève ПРИВЕТ")
    }

    func testTypedTextReplacesWholeTrackedBuffer() {
        let fixture = Fixture(text: "hello ghbdtn")
        var result: TextReplacementResult?

        XCTAssertTrue(fixture.editor.replaceTrackedText(
            scope: .typedText,
            transform: {
                $0 == "hello ghbdtn" ? TextTransformation(text: "hello привет") : nil
            },
            completion: { result = $0 }
        ))

        XCTAssertEqual(result, .replaced(TextTransformation(text: "hello привет")))
        XCTAssertEqual(fixture.eventReplacer.calls, [.init(deleteCount: 12, text: "hello привет")])
        XCTAssertEqual(fixture.buffer.snapshot(for: "editor")?.text, "hello привет")
    }

    func testLastWordReplacesWordAndPreservesTrailingWhitespace() {
        let fixture = Fixture(text: "hello ghbdtn./  ")
        var result: TextReplacementResult?

        XCTAssertTrue(fixture.editor.replaceTrackedText(
            scope: .lastWord,
            transform: {
                $0 == "ghbdtn./" ? TextTransformation(text: "приветю.") : nil
            },
            completion: { result = $0 }
        ))

        XCTAssertEqual(result, .replaced(TextTransformation(text: "приветю.")))
        XCTAssertEqual(fixture.eventReplacer.calls, [.init(deleteCount: 10, text: "приветю.  ")])
        XCTAssertEqual(fixture.buffer.snapshot(for: "editor")?.text, "hello приветю.  ")
    }

    func testSelectionOnlyDoesNotUseTrackedText() {
        let fixture = Fixture(text: "text")
        var result: TextReplacementResult?

        XCTAssertTrue(fixture.editor.replaceTrackedText(
            scope: .selectionOnly,
            transform: { _ in TextTransformation(text: "other") },
            completion: { result = $0 }
        ))

        XCTAssertEqual(result, .noText)
        XCTAssertTrue(fixture.eventReplacer.calls.isEmpty)
    }

    func testMissingPermissionReturnsUnavailable() {
        let fixture = Fixture(text: "text", isAllowed: false)
        var result: TextReplacementResult?

        XCTAssertTrue(fixture.editor.replaceTrackedText(
            scope: .typedText,
            transform: { _ in TextTransformation(text: "other") },
            completion: { result = $0 }
        ))

        XCTAssertEqual(result, .unavailable)
        XCTAssertTrue(fixture.eventReplacer.calls.isEmpty)
    }

    func testContextChangedByTransformPreventsReplacement() {
        let fixture = Fixture(text: "text")
        var result: TextReplacementResult?

        XCTAssertTrue(fixture.editor.replaceTrackedText(
            scope: .typedText,
            transform: { text in
                fixture.contextTracker.recordInteraction()
                return TextTransformation(text: text.uppercased())
            },
            completion: { result = $0 }
        ))

        XCTAssertEqual(result, .contextChanged)
        XCTAssertTrue(fixture.eventReplacer.calls.isEmpty)
        XCTAssertEqual(fixture.buffer.snapshot(for: "editor")?.text, "text")
    }

    func testApplicationChangedByTransformPreventsReplacement() {
        let fixture = Fixture(text: "text")
        var result: TextReplacementResult?

        XCTAssertTrue(fixture.editor.replaceTrackedText(
            scope: .typedText,
            transform: { text in
                fixture.applicationProvider.applicationID = "other"
                return TextTransformation(text: text.uppercased())
            },
            completion: { result = $0 }
        ))

        XCTAssertEqual(result, .contextChanged)
        XCTAssertTrue(fixture.eventReplacer.calls.isEmpty)
    }

    func testInteractionBeforeQueuedReplacementCancelsWithoutDeletingOrCommitting() {
        let fixture = Fixture(text: "abc")
        var pending: [() -> Void] = []
        let sender = CGEventTextReplacer(
            contextTracker: fixture.contextTracker,
            frontmostPID: { 1 },
            post: { _, _ in XCTFail("The original context is no longer current") },
            schedule: { pending.append($0) }
        )
        let editor = TrackedTextEventEditor(
            permission: fixture.permission,
            buffer: fixture.buffer,
            contextTracker: fixture.contextTracker,
            applicationProvider: fixture.applicationProvider,
            eventReplacer: sender
        )
        var result: TextReplacementResult?
        XCTAssertTrue(editor.replaceTrackedText(
            scope: .typedText,
            transform: { TextTransformation(text: $0.uppercased()) },
            completion: { result = $0 }
        ))
        XCTAssertNil(result)
        fixture.contextTracker.recordInteraction()
        pending.forEach { $0() }

        XCTAssertEqual(result, .contextChanged)
        XCTAssertNil(fixture.buffer.snapshot(for: "editor"))
        XCTAssertFalse(editor.isBusy)
    }

    func testSenderFailureDoesNotCommitBuffer() {
        let fixture = Fixture(text: "text")
        fixture.eventReplacer.result = false
        var result: TextReplacementResult?

        XCTAssertTrue(fixture.editor.replaceTrackedText(
            scope: .typedText,
            transform: { _ in TextTransformation(text: "TEXT") },
            completion: { result = $0 }
        ))

        XCTAssertEqual(result, .failed)
        XCTAssertEqual(fixture.buffer.snapshot(for: "editor")?.text, "text")
    }
}

private final class Fixture {
    let permission: FakeAccessibilityPermission
    let buffer = TrackedTextBuffer()
    let contextTracker = InputContextTracker()
    let applicationProvider = FakeFrontmostApplicationProvider(applicationID: "editor")
    let eventReplacer = FakeTextEventReplacer()
    let editor: TrackedTextEventEditor

    init(text: String, isAllowed: Bool = true, matchesTextBeforeCursor: ((String) -> Bool)? = nil) {
        permission = FakeAccessibilityPermission(isAllowed: isAllowed)
        buffer.recordPrintableText(text, applicationID: "editor")
        editor = TrackedTextEventEditor(
            permission: permission,
            buffer: buffer,
            contextTracker: contextTracker,
            applicationProvider: applicationProvider,
            eventReplacer: eventReplacer,
            matchesTextBeforeCursor: matchesTextBeforeCursor
        )
    }
}

private final class PendingWriter: TextBeforeCursorWriting {
    var original: String?
    var replacement: String?
    var isCurrent: (() -> Bool)?
    var finish: ((Bool) -> Void)?

    func replaceTextBeforeCursor(
        _ original: String, with replacement: String,
        isContextCurrent: @escaping () -> Bool, completion: @escaping (Bool) -> Void
    ) {
        self.original = original
        self.replacement = replacement
        isCurrent = isContextCurrent
        finish = completion
    }
}

private final class FakeAccessibilityPermission: AccessibilityPermissionChecking {
    var isAllowed: Bool

    init(isAllowed: Bool) {
        self.isAllowed = isAllowed
    }
}

private final class FakeFrontmostApplicationProvider: FrontmostApplicationProviding {
    var applicationID: String?

    init(applicationID: String?) {
        self.applicationID = applicationID
    }
}

private final class FakeTextEventReplacer: TrackedTextEventReplacing {
    struct Call: Equatable {
        let deleteCount: Int
        let text: String
    }

    var calls: [Call] = []
    var result = true
    var isBusy = false

    func replaceSuffix(
        deleting characterCount: Int,
        with inputs: [TrackedKeyInput],
        completion: @escaping (Bool) -> Void
    ) -> Bool {
        guard !isBusy else { return false }
        calls.append(Call(
            deleteCount: characterCount,
            text: inputs.map(\.text).joined()
        ))
        completion(result)
        return true
    }
}
