// SPDX-FileCopyrightText: 2026 Vitalik Makhnev
// SPDX-License-Identifier: MIT AND LicenseRef-Commons-Clause-1.0

import AppKit
import LanguageSwitcherApplication
import LanguageSwitcherDomain
@testable import LanguageSwitcherMacOS
import XCTest

final class CGEventKeyboardMonitorTrackingTests: XCTestCase {
    func testExclusionsPreserveTheOwnerOfAKeyAcrossApplicationChanges() throws {
        let app = TrackingApplicationProvider()
        let chord = TextShortcutChord(modifiers: .command, key: .alphanumeric(.init(rawValue: "K")!))
        var activations = 0
        let (monitor, buffer) = makeMonitor(
            modifiers: [.command], shortcuts: [.convertToNextLayout: .once(chord)], app: app,
            diagnostics: { if $0.hasPrefix("shortcut.activated") { activations += 1 } }
        )
        var terminal = ApplicationKeyboardRules()
        terminal.enabled = false
        var editor = ApplicationKeyboardRules()
        editor.command = false
        monitor.updateApplicationRules(["terminal": terminal, "editor": editor])
        func press(_ type: NSEvent.EventType, repeatKey: Bool = false) throws -> Bool {
            try sendKey(keyCode: 40, characters: "k", flags: type == .keyDown ? .command : [],
                        type: type, isRepeat: repeatKey, intercept: true, to: monitor)
        }
        try type("abc", into: monitor)
        XCTAssertTrue(try press(.keyDown))
        app.applicationID = "terminal"
        XCTAssertTrue(try press(.keyDown, repeatKey: true))
        XCTAssertTrue(try press(.keyUp))
        XCTAssertEqual(activations, 0)
        XCTAssertNil(buffer.snapshot(for: "editor"))
        try type("ignored", into: monitor)
        XCTAssertNil(buffer.snapshot(for: "terminal"))
        XCTAssertFalse(try press(.keyDown))
        app.applicationID = "editor"
        XCTAssertFalse(try press(.keyDown, repeatKey: true))
        XCTAssertFalse(try press(.keyUp))
        XCTAssertTrue(try press(.keyDown))
        XCTAssertTrue(try press(.keyUp))
        XCTAssertEqual(activations, 1)
        XCTAssertTrue(try press(.keyDown))
        editor.textShortcuts = false
        monitor.updateApplicationRules(["editor": editor])
        XCTAssertTrue(try press(.keyUp))
        XCTAssertEqual(activations, 1)
        XCTAssertFalse(try press(.keyDown))
        XCTAssertFalse(try press(.keyUp))
        try type("ignored", into: monitor)
        XCTAssertNil(buffer.snapshot(for: "editor"))
        monitor.updateApplicationRules([:])
        try type("new", into: monitor)
        XCTAssertEqual(buffer.snapshot(for: "editor")?.text, "new")
    }

    func testShortcutDoesNotCrossAppsBeforeActivationNotificationEvenWithoutRules() throws {
        let app = TrackingApplicationProvider()
        let key = TextShortcutKey.alphanumeric(.init(rawValue: "K")!)
        var activations = 0
        let (monitor, _) = makeMonitor(
            shortcuts: [.convertToNextLayout: .once(TextShortcutChord(modifiers: .command, key: key))],
            app: app, diagnostics: { if $0.hasPrefix("shortcut.activated") { activations += 1 } }
        )
        XCTAssertTrue(try sendKey(keyCode: 40, characters: "k", flags: .command, intercept: true, to: monitor))
        app.applicationID = "terminal"
        XCTAssertTrue(try sendKey(keyCode: 40, characters: "k", type: .keyUp, intercept: true, to: monitor))
        XCTAssertEqual(activations, 0)
    }

    func testQueuedModifierSwitchSurvivesTypingButNotAppRuleOrMonitorChanges() throws {
        let app = TrackingApplicationProvider()
        var switches = 0
        let (monitor, _) = makeMonitor(modifiers: [.command], shortcuts: [:], app: app,
                                       onSwitch: { switches += 1 })
        func tap() throws {
            for down in [true, false] {
                let event = try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: 55, keyDown: down))
                event.type = .flagsChanged
                event.flags = down ? .maskCommand : []
                monitor.handle(type: .flagsChanged, event: event)
            }
        }
        func flush() {
            let drained = expectation(description: "main queue processed")
            DispatchQueue.main.async { drained.fulfill() }
            wait(for: [drained], timeout: 1)
        }
        try tap()
        try type("x", into: monitor)
        flush()
        XCTAssertEqual(switches, 1)
        try tap()
        app.applicationID = "terminal"
        flush()
        XCTAssertEqual(switches, 1)
        try tap()
        var rule = ApplicationKeyboardRules()
        rule.command = false
        monitor.updateApplicationRules(["terminal": rule])
        flush()
        XCTAssertEqual(switches, 1)
        monitor.updateApplicationRules([:])
        try tap()
        monitor.stop()
        flush()
        XCTAssertEqual(switches, 1)
    }

    func testPerAppModifierRulesCannotEnableGloballyDisabledShortcuts() throws {
        let context = InputContextTracker()
        let (monitor, _) = makeMonitor(modifiers: [.command], shortcuts: [:], contextTracker: context)
        var rule = ApplicationKeyboardRules()
        rule.textShortcuts = false
        monitor.updateApplicationRules(["editor": rule])

        func recognizedTap(_ code: CGKeyCode, _ mask: CGEventFlags) throws -> Bool {
            let before = context.generation
            for down in [true, false] {
                let event = try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down))
                event.type = .flagsChanged
                event.flags = down ? mask : []
                monitor.handle(type: .flagsChanged, event: event)
            }
            return !context.isCurrent(before)
        }

        XCTAssertTrue(try recognizedTap(55, .maskCommand))
        XCTAssertFalse(try recognizedTap(63, .maskSecondaryFn))
        rule.command = false
        monitor.updateApplicationRules(["editor": rule])
        XCTAssertFalse(try recognizedTap(55, .maskCommand))
        monitor.updateApplicationRules([:])
        XCTAssertTrue(try recognizedTap(55, .maskCommand))
    }

    func testDoublePressCannotSpanRuleChanges() throws {
        let chord = TextShortcutChord(modifiers: .control, key: .alphanumeric(.init(rawValue: "K")!))
        var activations = 0
        let (monitor, _) = makeMonitor(
            shortcuts: [.convertToNextLayout: .repeatTwice(chord)],
            diagnostics: { if $0.hasPrefix("shortcut.activated") { activations += 1 } }
        )
        func tap() throws {
            try sendKey(keyCode: 40, characters: "k", flags: .control, intercept: true, to: monitor)
            try sendKey(keyCode: 40, characters: "k", type: .keyUp, intercept: true, to: monitor)
        }
        try tap()
        var rule = ApplicationKeyboardRules()
        rule.enabled = false
        monitor.updateApplicationRules(["editor": rule])
        monitor.updateApplicationRules([:])
        try tap()
        XCTAssertEqual(activations, 0)
        try tap()
        XCTAssertEqual(activations, 1)
    }

    func testSwitchingAloneTracksInteractionWithoutKeepingTypedText() throws {
        let context = InputContextTracker()
        let (monitor, buffer) = makeMonitor(
            modifiers: [.command], shortcuts: [:], contextTracker: context
        )
        let generation = context.generation
        try type("example", into: monitor)
        XCTAssertFalse(context.isCurrent(generation))
        XCTAssertNil(buffer.snapshot(for: "editor"))
    }

    func testSelectionOnlyRecognizesShortcutWithoutKeepingTypedText() throws {
        let chord = TextShortcutChord(modifiers: .control, key: .alphanumeric(.init(rawValue: "K")!))
        var activations = 0
        let (monitor, buffer) = makeMonitor(
            shortcuts: [.convertToNextLayout: .once(chord)],
            scope: .selectionOnly,
            diagnostics: { if $0.hasPrefix("shortcut.activated") { activations += 1 } }
        )
        try type("example", into: monitor)
        XCTAssertNil(buffer.snapshot(for: "editor"))
        try sendKey(keyCode: 40, characters: "k", flags: .control, intercept: true, to: monitor)
        try sendKey(keyCode: 40, characters: "k", type: .keyUp, intercept: true, to: monitor)
        XCTAssertEqual(activations, 1)
    }

    func testStoppingMonitorClearsTypedTextInBothTrackingModes() throws {
        for scope in [TextConversionScope.lastWord, .typedText] {
            let (monitor, buffer) = makeMonitor(scope: scope)
            try type("example", into: monitor)
            XCTAssertEqual(buffer.snapshot(for: "editor")?.text, "example")
            monitor.stop()
            XCTAssertNil(buffer.snapshot(for: "editor"))
        }
    }

    func testStartUsesTheConfiguredInputMonitoringPermission() {
        let monitor = CGEventKeyboardMonitor(
            modifierShortcuts: [], maximumModifierTapDuration: 0.2,
            maximumTextShortcutMultiPressInterval: 0.3, textShortcuts: [:],
            textConversionScope: .lastWord,
            trackedTextBuffer: TrackedTextBuffer(), contextTracker: InputContextTracker(),
            applicationProvider: TrackingApplicationProvider(), onModifierTrigger: {}, onTextAction: { _ in },
            onUnavailable: {}, inputMonitoringPermission: DeniedInputMonitoringPermission()
        )
        XCTAssertFalse(monitor.start())
        XCTAssertFalse(monitor.isRunning)
        XCTAssertEqual(monitor.textShortcutInterception, .inactive)
    }

    func testInterceptedDoublePressConsumesWholeKeyPressAndPreservesTypedText() throws {
        let chord = TextShortcutChord(modifiers: .control, key: .alphanumeric(.init(rawValue: "K")!))
        for characters in ["k", "л"] {
            var activations: [String] = []
            let context = InputContextTracker()
            let (monitor, buffer) = makeMonitor(
                shortcuts: [.convertToNextLayout: .repeatTwice(chord)],
                contextTracker: context,
                diagnostics: { if $0.hasPrefix("shortcut.activated") { activations.append($0) } }
            )
            try type("example", into: monitor)
            let generation = context.generation

            XCTAssertTrue(try sendKey(keyCode: 40, characters: characters, flags: .control,
                                      intercept: true, to: monitor))
            XCTAssertTrue(try sendKey(keyCode: 40, characters: characters, isRepeat: true,
                                      intercept: true, to: monitor))
            XCTAssertTrue(try sendKey(keyCode: 40, characters: characters, type: .keyUp,
                                      intercept: true, to: monitor))
            XCTAssertTrue(activations.isEmpty)
            XCTAssertTrue(try sendKey(keyCode: 40, characters: characters, flags: .control,
                                      intercept: true, to: monitor))
            XCTAssertTrue(try sendKey(keyCode: 40, characters: characters, type: .keyUp,
                                      intercept: true, to: monitor))
            XCTAssertEqual(activations.count, 1)
            XCTAssertEqual(buffer.snapshot(for: "editor")?.text, "example")
            XCTAssertEqual(context.generation, generation)
        }
    }

    func testUnownedPressAndItsRepeatAndReleasePassThrough() throws {
        let chord = TextShortcutChord(modifiers: .control, key: .alphanumeric(.init(rawValue: "K")!))
        let (monitor, buffer) = makeMonitor(shortcuts: [.convertToNextLayout: .once(chord)])

        XCTAssertFalse(try sendKey(keyCode: 40, characters: "k", intercept: true, to: monitor))
        XCTAssertEqual(buffer.snapshot(for: "editor")?.text, "k")
        XCTAssertFalse(try sendKey(keyCode: 40, characters: "k", flags: .control,
                                   isRepeat: true, intercept: true, to: monitor))
        XCTAssertFalse(try sendKey(keyCode: 40, characters: "k", flags: .control,
                                   type: .keyUp, intercept: true, to: monitor))
        XCTAssertFalse(try sendKey(keyCode: 40, characters: "k", flags: [.control, .shift],
                                   intercept: true, to: monitor))
        XCTAssertFalse(try sendKey(keyCode: 40, characters: "k", flags: [.control, .function],
                                   intercept: true, to: monitor))
    }

    func testConfiguredLetterPassesThroughWithoutRecognizingGestureWhenInterceptionIsUnavailable() throws {
        let key = TextShortcutKey.alphanumeric(ShortcutAlphanumericKey(rawValue: "K")!)
        let chord = TextShortcutChord(modifiers: .control, key: key)
        for characters in ["k", "л"] {
            var activations: [String] = []
            let context = InputContextTracker()
            let (monitor, buffer) = makeMonitor(
                shortcuts: [.convertToNextLayout: .repeatTwice(chord)],
                contextTracker: context,
                diagnostics: { message in
                    if message.hasPrefix("shortcut.activated") { activations.append(message) }
                }
            )
            try type("example", into: monitor)
            try sendKey(keyCode: 40, characters: characters, to: monitor)
            XCTAssertEqual(buffer.snapshot(for: "editor")?.text, "example" + characters)
            try sendKey(keyCode: 40, characters: characters, type: .keyUp, to: monitor)
            let generationBeforeShortcut = context.generation
            XCTAssertFalse(try sendKey(keyCode: 40, characters: characters, flags: .control, to: monitor))
            XCTAssertNil(buffer.snapshot(for: "editor"))
            try sendKey(keyCode: 40, characters: characters, type: .keyUp, to: monitor)
            XCTAssertTrue(activations.isEmpty)
            try sendKey(keyCode: 40, characters: characters, flags: .control, to: monitor)
            try sendKey(keyCode: 40, characters: characters, type: .keyUp, to: monitor)
            XCTAssertEqual(context.generation, generationBeforeShortcut + 2)
            XCTAssertTrue(activations.isEmpty, "The foreground app received both presses")
        }
    }

    func testBackspaceRemovesOneTrackedCharacter() throws {
        for flags: NSEvent.ModifierFlags in [[], .shift] {
            let (monitor, buffer) = makeMonitor()
            try type("one two", into: monitor)

            try sendKey(keyCode: 51, characters: "\u{7f}", flags: flags, to: monitor)

            let snapshot = try XCTUnwrap(buffer.snapshot(for: "editor"))
            XCTAssertEqual(snapshot.text, "one tw")
            XCTAssertEqual(snapshot.inputs.map(\.text).joined(), "one tw")
        }
    }

    func testTracksTextAcrossEmojiAndJoinerEvents() throws {
        let cases: [([String], String)] = [
            (["hello ", "👩‍💻", " world"], "hello 👩‍💻 world"),
            (["hello ", "👩", "\u{200D}", "💻", " world"], "hello 👩‍💻 world"),
            (["text ", "می", "\u{200C}", "روم"], "text می‌روم"),
            (["flag ", "🏴", "\u{E0067}\u{E0062}\u{E0073}\u{E0063}\u{E0074}\u{E007F}"],
             "flag 🏴\u{E0067}\u{E0062}\u{E0073}\u{E0063}\u{E0074}\u{E007F}")
        ]
        for (events, expected) in cases {
            let (monitor, buffer) = makeMonitor()
            for text in events {
                try sendKey(keyCode: 0, characters: text, to: monitor)
            }
            XCTAssertEqual(buffer.snapshot(for: "editor")?.text, expected)
        }
    }

    func testControlCharacterStillClearsTrackedText() throws {
        let (monitor, buffer) = makeMonitor()
        try type("text", into: monitor)

        try sendKey(keyCode: 0, characters: "\u{001B}", to: monitor)

        XCTAssertNil(buffer.snapshot(for: "editor"))
    }

    func testModifiedBackspaceInvalidatesTrackedText() throws {
        for flags in modifiedBackspaceFlags {
            let (monitor, buffer) = makeMonitor()
            try type("one two", into: monitor)
            XCTAssertNotNil(buffer.snapshot(for: "editor"))

            try sendKey(keyCode: 51, characters: "\u{7f}", flags: flags, to: monitor)

            XCTAssertNil(buffer.snapshot(for: "editor"), "Modifier flags: \(flags.rawValue)")
        }
    }

    func testTypingAfterModifiedBackspaceStartsFreshTrackedText() throws {
        for flags in modifiedBackspaceFlags {
            let (monitor, buffer) = makeMonitor()
            try type("one two", into: monitor)
            let previous = try XCTUnwrap(buffer.snapshot(for: "editor"))
            try sendKey(keyCode: 51, characters: "\u{7f}", flags: flags, to: monitor)

            try type("new", into: monitor)

            let current = try XCTUnwrap(buffer.snapshot(for: "editor"))
            XCTAssertFalse(buffer.isCurrent(previous))
            XCTAssertEqual(current.text, "new", "Modifier flags: \(flags.rawValue)")
            XCTAssertEqual(current.inputs.map(\.text).joined(), "new")
        }
    }

    private var modifiedBackspaceFlags: [NSEvent.ModifierFlags] {
        let modifiers: [NSEvent.ModifierFlags] = [.option, .command, .control, .function]
        return modifiers + modifiers.map { $0.union(.shift) }
    }

    private func makeMonitor(
        modifiers: [ModifierShortcut] = [],
        shortcuts: [TextAction: TextActionShortcut] = [
            .convertToNextLayout: .once(TextShortcutChord(modifiers: [.control, .shift], functionKey: nil))
        ],
        scope: TextConversionScope = .lastWord,
        contextTracker: InputContextTracker = InputContextTracker(),
        app: TrackingApplicationProvider = TrackingApplicationProvider(),
        onSwitch: @escaping () -> Void = { XCTFail("Unexpected input-source switch") },
        diagnostics: ((String) -> Void)? = nil
    ) -> (CGEventKeyboardMonitor, TrackedTextBuffer) {
        let buffer = TrackedTextBuffer()
        let monitor = CGEventKeyboardMonitor(
            modifierShortcuts: modifiers,
            maximumModifierTapDuration: 0.2,
            maximumTextShortcutMultiPressInterval: 0.3,
            textShortcuts: shortcuts,
            textConversionScope: scope,
            trackedTextBuffer: buffer,
            contextTracker: contextTracker,
            applicationProvider: app,
            onModifierTrigger: onSwitch,
            onTextAction: { _ in XCTFail("An offscreen monitor must not dispatch a text action") },
            onUnavailable: { XCTFail("No event tap should be started") },
            diagnostics: diagnostics
        )
        return (monitor, buffer)
    }

    private func type(_ text: String, into monitor: CGEventKeyboardMonitor) throws {
        for character in text {
            try sendKey(keyCode: 0, characters: String(character), to: monitor)
        }
    }

    @discardableResult
    private func sendKey(
        keyCode: UInt16,
        characters: String,
        flags: NSEvent.ModifierFlags = [],
        type: NSEvent.EventType = .keyDown,
        isRepeat: Bool = false,
        intercept: Bool = false,
        to monitor: CGEventKeyboardMonitor
    ) throws -> Bool {
        let event = try XCTUnwrap(NSEvent.keyEvent(
            with: type,
            location: .zero,
            modifierFlags: flags,
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: 0,
            context: nil,
            characters: characters,
            charactersIgnoringModifiers: characters,
            isARepeat: isRepeat,
            keyCode: keyCode
        )?.cgEvent)
        let utf16 = Array(characters.utf16)
        event.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: utf16)
        return monitor.handle(type: type == .keyDown ? .keyDown : .keyUp, event: event,
                              interceptionAllowed: intercept)
    }
}

private final class DeniedInputMonitoringPermission: InputMonitoringPermissionChecking {
    let isAllowed = false
}

private final class TrackingApplicationProvider: FrontmostApplicationProviding {
    var applicationID: String? = "editor"
}
