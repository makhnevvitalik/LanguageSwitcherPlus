// SPDX-FileCopyrightText: 2026 Vitalik Makhnev
// SPDX-License-Identifier: MIT AND LicenseRef-Commons-Clause-1.0

import AppKit
import CoreGraphics
import Foundation

public protocol SelectedTextEventReplacing: AnyObject {
    var isBusy: Bool { get }

    @discardableResult
    func replaceSelection(
        with text: String,
        completion: @escaping (Bool) -> Void
    ) -> Bool
}

protocol TrackedTextEventReplacing: AnyObject {
    var isBusy: Bool { get }

    @discardableResult
    func replaceSuffix(
        deleting characterCount: Int,
        with inputs: [TrackedKeyInput],
        completion: @escaping (Bool) -> Void
    ) -> Bool
}

public final class CGEventTextReplacer: SelectedTextEventReplacing {
    private static let compositionCommitKeyCodes: [CGKeyCode] = [49, 123, 124]

    private let makeSource: (CGEventSourceStateID) -> CGEventSource?
    private let post: (CGEventTapLocation, CGEvent) -> Void
    private let schedule: (@escaping () -> Void) -> Void
    private let contextTracker: InputContextTracker
    private let frontmostPID: () -> pid_t?
    public private(set) var isBusy = false

    public convenience init(contextTracker: InputContextTracker) {
        self.init(
            contextTracker: contextTracker,
            frontmostPID: { NSWorkspace.shared.frontmostApplication?.processIdentifier },
            makeSource: {
                CGEventSource(stateID: $0)
            },
            post: {
                $1.post(tap: $0)
            },
            schedule: {
                DispatchQueue.main.async(execute: $0)
            }
        )
    }

    init(
        contextTracker: InputContextTracker,
        frontmostPID: @escaping () -> pid_t?,
        makeSource: @escaping (CGEventSourceStateID) -> CGEventSource? = {
            CGEventSource(stateID: $0)
        },
        post: @escaping (CGEventTapLocation, CGEvent) -> Void,
        schedule: @escaping (@escaping () -> Void) -> Void
    ) {
        self.contextTracker = contextTracker
        self.frontmostPID = frontmostPID
        self.makeSource = makeSource
        self.post = post
        self.schedule = schedule
    }

    func replaceSuffix(
        deleting characterCount: Int,
        with inputs: [TrackedKeyInput],
        completion: @escaping (Bool) -> Void
    ) -> Bool {
        guard !isBusy else { return false }
        guard characterCount >= 0, let targetPID = frontmostPID() else {
            completion(false)
            return true
        }
        let generation = contextTracker.generation

        var eventPairs: [[CGEvent]] = []
        for keyCode in Self.compositionCommitKeyCodes {
            guard let pair = makeKeyPair(keyCode: keyCode, flags: []) else {
                completion(false)
                return true
            }
            eventPairs.append(pair)
        }

        for _ in 0...characterCount {
            guard let pair = makeKeyPair(keyCode: 51, flags: []) else {
                completion(false)
                return true
            }
            eventPairs.append(pair)
        }

        for input in inputs {
            let utf16 = Array(input.text.utf16)
            guard let pair = makeKeyPair(
                keyCode: CGKeyCode(input.keyCode),
                flags: CGEventFlags(rawValue: input.eventFlags),
                unicode: utf16
            ) else {
                completion(false)
                return true
            }
            eventPairs.append(pair)
        }

        return post(eventPairs, targetPID: targetPID, generation: generation, completion: completion)
    }

    public func replaceSelection(
        with text: String,
        completion: @escaping (Bool) -> Void
    ) -> Bool {
        postUnicodeEvents(text.lazy.map(String.init), completion: completion)
    }

    /// Post one marked key pair per nonempty string. The caller verifies the editor's result.
    @discardableResult
    public func postUnicodeEvents(
        _ parts: some Collection<String>,
        completion: @escaping (Bool) -> Void
    ) -> Bool {
        guard !isBusy else { return false }
        guard !parts.isEmpty, let targetPID = frontmostPID() else {
            completion(false)
            return true
        }
        let generation = contextTracker.generation

        var eventPairs: [[CGEvent]] = []
        for part in parts {
            guard !part.isEmpty, let pair = makeKeyPair(
                keyCode: 0,
                flags: [],
                unicode: Array(part.utf16)
            ) else {
                completion(false)
                return true
            }
            eventPairs.append(pair)
        }

        return post(eventPairs, targetPID: targetPID, generation: generation, completion: completion)
    }

    private func post(
        _ eventPairs: [[CGEvent]],
        targetPID: pid_t,
        generation: UInt64,
        completion: @escaping (Bool) -> Void
    ) -> Bool {
        isBusy = true
        var cancelled = false
        for pair in eventPairs {
            schedule { [contextTracker, frontmostPID, post] in
                guard !cancelled else { return }
                guard contextTracker.isCurrent(generation) else {
                    cancelled = true
                    return
                }
                // A workspace activation notification may arrive after the next queued pair.
                guard frontmostPID() == targetPID else {
                    contextTracker.recordInteraction()
                    cancelled = true
                    return
                }
                // Always release a key once its key-down has been posted.
                pair.forEach { post(.cgSessionEventTap, $0) }
            }
        }
        schedule { [weak self] in
            guard let self else { return }
            self.isBusy = false
            completion(!cancelled)
        }
        return true
    }

    private func makeKeyPair(
        keyCode: CGKeyCode,
        flags: CGEventFlags,
        unicode: [UniChar]? = nil
    ) -> [CGEvent]? {
        guard let source = makeSource(.combinedSessionState),
              let keyDown = CGEvent(
                  keyboardEventSource: source,
                  virtualKey: keyCode,
                  keyDown: true
              ),
              let keyUp = CGEvent(
                  keyboardEventSource: source,
                  virtualKey: keyCode,
                  keyDown: false
              ) else {
            return nil
        }

        keyDown.flags = flags
        keyUp.flags = flags
        for event in [keyDown, keyUp] {
            event.setIntegerValueField(
                .eventSourceUserData,
                value: KeyboardCommandEventMarker.value
            )
            if let unicode {
                unicode.withUnsafeBufferPointer { buffer in
                    event.keyboardSetUnicodeString(
                        stringLength: buffer.count,
                        unicodeString: buffer.baseAddress
                    )
                }
            }
        }
        return [keyDown, keyUp]
    }
}

extension CGEventTextReplacer: TrackedTextEventReplacing {}
