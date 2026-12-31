// SPDX-FileCopyrightText: 2026 Vitalik Makhnev
// SPDX-License-Identifier: MIT AND LicenseRef-Commons-Clause-1.0

@testable import LanguageSwitcherMacOS
import CoreGraphics
import LanguageSwitcherDomain
import XCTest

final class CGEventTextReplacerTests: XCTestCase {
    func testUnicodeEventKeepsNewlinesAndUnicodeInOneMarkedKeyPair() {
        var events: [CGEvent] = []
        let replacer = immediateReplacer { events.append($0) }
        let text = String(repeating: "🙂 one\n\nдва e\u{301}  \n", count: 50)
        var result: Bool?
        XCTAssertTrue(replacer.postUnicodeEvents([text]) { result = $0 })

        XCTAssertEqual(result, true)
        XCTAssertEqual(events.count, 2)
        guard events.count == 2 else { return }
        XCTAssertEqual(events.map(\.type), [.keyDown, .keyUp])
        for event in events {
            XCTAssertTrue(unicodeString(from: event).utf16.elementsEqual(text.utf16))
            XCTAssertEqual(event.getIntegerValueField(.eventSourceUserData), KeyboardCommandEventMarker.value)
        }
    }

    func testUnicodeEventsCancelOnProcessChangeBeforeDelivery() {
        var pid: pid_t = 1
        var queue: [() -> Void] = []
        let replacer = CGEventTextReplacer(
            contextTracker: InputContextTracker(), frontmostPID: { pid },
            post: { _, _ in XCTFail("No input may be sent to a different process") },
            schedule: { queue.append($0) }
        )
        var results: [Bool] = []
        XCTAssertTrue(replacer.postUnicodeEvents(["one\ntwo"]) { results.append($0) })
        pid = 2
        runAll(&queue)
        XCTAssertEqual(results, [false])
        XCTAssertFalse(replacer.isBusy)
    }

    func testEmptyUnicodePartRejectsEntireSequenceWithoutPostingRawKey() {
        let replacer = immediateReplacer { _ in XCTFail("No part of an invalid sequence should be posted") }
        var results: [Bool] = []
        for parts in [[], ["one", "", "two"]] {
            XCTAssertTrue(replacer.postUnicodeEvents(parts) { results.append($0) })
        }
        XCTAssertEqual(results, [false, false])
        XCTAssertFalse(replacer.isBusy)
    }

    func testProcessChangeBeforeFirstPairCancelsAllQueuedDeletions() {
        var pid: pid_t = 1
        var queue: [() -> Void] = []
        var results: [Bool] = []
        let replacer = CGEventTextReplacer(
            contextTracker: InputContextTracker(), frontmostPID: { pid },
            post: { _, _ in XCTFail("No input may be sent to a different process") },
            schedule: { queue.append($0) }
        )
        XCTAssertTrue(replacer.replaceSuffix(deleting: 3, with: []) { results.append($0) })
        pid = 2
        runAll(&queue)
        XCTAssertEqual(results, [false])
        XCTAssertFalse(replacer.isBusy)
    }

    func testProcessChangeDuringDeletionStopsBeforeNextPairWithoutWaitingForNotification() {
        var pid: pid_t = 1
        var sent: [CGEventType] = []
        var result: Bool?
        let replacer = CGEventTextReplacer(
            contextTracker: InputContextTracker(), frontmostPID: { pid },
            post: { _, event in
                if event.getIntegerValueField(.keyboardEventKeycode) == 51 {
                    sent.append(event.type)
                    pid = 2
                }
            },
            schedule: { $0() }
        )
        XCTAssertTrue(replacer.replaceSuffix(deleting: 3, with: []) { result = $0 })
        XCTAssertEqual(sent, [.keyDown, .keyUp])
        XCTAssertEqual(result, false)
    }

    func testInteractionDuringSelectionFinishesCurrentKeyPairAndCancelsTheRest() {
        let context = InputContextTracker()
        var posted: [CGEventType] = []
        var results: [Bool] = []
        let replacer = CGEventTextReplacer(
            contextTracker: context, frontmostPID: { 1 },
            post: { _, event in
                posted.append(event.type)
                if posted.count == 1 { context.recordInteraction() }
            },
            schedule: { $0() }
        )
        XCTAssertTrue(replacer.replaceSelection(with: "abc") { results.append($0) })
        XCTAssertEqual(posted, [.keyDown, .keyUp])
        XCTAssertEqual(results, [false])
        XCTAssertTrue(replacer.replaceSelection(with: "d") { results.append($0) })
        XCTAssertEqual(results, [false, true])
    }

    func testCommitsInputCompositionBeforeReplacingTrackedSuffix() {
        var postedEvents: [CGEvent] = []
        let replacer = immediateReplacer { postedEvents.append($0) }

        XCTAssertTrue(replacer.replaceSuffix(
            deleting: 1,
            with: [TrackedKeyInput(character: "ы", keyCode: 1, eventFlags: 0)],
            completion: { _ in }
        ))

        XCTAssertEqual(
            stride(from: 0, to: postedEvents.count, by: 2).map {
                postedEvents[$0].getIntegerValueField(.keyboardEventKeycode)
            },
            [49, 123, 124, 51, 51, 1]
        )
    }

    func testReplaysTheOriginalPhysicalKeyAfterCommittedCompositionAndDeletion() {
        var postedEvents: [CGEvent] = []
        var immediate: [() -> Void] = []
        var result: Bool?
        let replacer = CGEventTextReplacer(
            contextTracker: InputContextTracker(), frontmostPID: { 1 },
            post: { _, event in postedEvents.append(event) },
            schedule: { immediate.append($0) }
        )

        XCTAssertTrue(replacer.replaceSuffix(
            deleting: 1,
            with: [
                TrackedKeyInput(character: "ы", keyCode: 1, eventFlags: 0x20000)
            ],
            completion: { result = $0 }
        ))

        runAll(&immediate)
        XCTAssertEqual(postedEvents.count, 12)
        XCTAssertEqual(
            postedEvents.suffix(2).map { $0.getIntegerValueField(.keyboardEventKeycode) },
            [1, 1]
        )
        XCTAssertEqual(postedEvents[10].flags.rawValue, 0x20000)
        XCTAssertEqual(postedEvents[11].flags.rawValue, 0x20000)
        XCTAssertEqual(unicodeString(from: postedEvents[10]), "ы")
        XCTAssertEqual(result, true)
    }

    func testCreatesMarkedBackspacesFollowedByOneUnicodePairPerCharacter() {
        var postedEvents: [CGEvent] = []
        let replacer = immediateReplacer { postedEvents.append($0) }
        var result: Bool?

        XCTAssertTrue(replacer.replaceSuffix(
            deleting: 2,
            with: Array("привет").map {
                TrackedKeyInput(character: $0, keyCode: 0, eventFlags: 0)
            },
            completion: { result = $0 }
        ))

        XCTAssertEqual(result, true)
        XCTAssertEqual(postedEvents.count, 24)
        XCTAssertEqual(
            postedEvents.map { $0.getIntegerValueField(.keyboardEventKeycode) },
            [49, 49, 123, 123, 124, 124]
                + Array(repeating: 51, count: 6)
                + Array(repeating: 0, count: 12)
        )
        XCTAssertTrue(postedEvents.allSatisfy {
            $0.getIntegerValueField(.eventSourceUserData) == KeyboardCommandEventMarker.value
        })
        XCTAssertEqual(
            stride(from: 12, to: postedEvents.count, by: 2).map {
                unicodeString(from: postedEvents[$0])
            },
            Array("привет").map(String.init)
        )
        XCTAssertEqual(
            stride(from: 13, to: postedEvents.count, by: 2).map {
                unicodeString(from: postedEvents[$0])
            },
            Array("привет").map(String.init)
        )
    }

    func testKeepsExtendedGraphemeInOneEventPair() {
        var postedEvents: [CGEvent] = []
        let replacer = immediateReplacer { postedEvents.append($0) }

        XCTAssertTrue(replacer.replaceSuffix(
            deleting: 0,
            with: [TrackedKeyInput(character: "👨‍👩‍👧", keyCode: 0, eventFlags: 0)],
            completion: { _ in }
        ))

        XCTAssertEqual(postedEvents.count, 10)
        XCTAssertEqual(unicodeString(from: postedEvents[8]), "👨‍👩‍👧")
        XCTAssertEqual(unicodeString(from: postedEvents[9]), "👨‍👩‍👧")
    }

    func testReplacesSelectionWithOnlyUnicodeEventPairs() {
        var postedEvents: [CGEvent] = []
        let replacer = immediateReplacer { postedEvents.append($0) }
        var result: Bool?

        XCTAssertTrue(replacer.replaceSelection(
            with: "привет",
            completion: { result = $0 }
        ))

        XCTAssertEqual(result, true)
        XCTAssertEqual(postedEvents.count, 12)
        XCTAssertEqual(
            postedEvents.map { $0.getIntegerValueField(.keyboardEventKeycode) },
            Array(repeating: 0, count: 12)
        )
        XCTAssertEqual(
            stride(from: 0, to: postedEvents.count, by: 2).map {
                unicodeString(from: postedEvents[$0])
            },
            Array("привет").map(String.init)
        )
    }

    func testEmptyReplacementPostsOnlyBackspaces() {
        var postedEvents: [CGEvent] = []
        let replacer = immediateReplacer { postedEvents.append($0) }

        XCTAssertTrue(replacer.replaceSuffix(
            deleting: 1,
            with: [],
            completion: { _ in }
        ))

        XCTAssertEqual(postedEvents.count, 10)
    }

    private func unicodeString(from event: CGEvent) -> String {
        var length = 0
        event.keyboardGetUnicodeString(
            maxStringLength: 0,
            actualStringLength: &length,
            unicodeString: nil
        )
        var buffer = [UniChar](repeating: 0, count: length)
        event.keyboardGetUnicodeString(
            maxStringLength: buffer.count,
            actualStringLength: &length,
            unicodeString: &buffer
        )
        return String(utf16CodeUnits: buffer, count: length)
    }

    private func runAll(_ work: inout [() -> Void]) {
        while !work.isEmpty {
            work.removeFirst()()
        }
    }

    private func immediateReplacer(
        post: @escaping (CGEvent) -> Void
    ) -> CGEventTextReplacer {
        CGEventTextReplacer(
            contextTracker: InputContextTracker(), frontmostPID: { 1 },
            post: { _, event in post(event) },
            schedule: { $0() }
        )
    }
}
