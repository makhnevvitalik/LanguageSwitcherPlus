// SPDX-FileCopyrightText: 2026 Vitalik Makhnev
// SPDX-License-Identifier: MIT AND LicenseRef-Commons-Clause-1.0

import LanguageSwitcherDomain

/// Replaces an exact range ending at the caret, including trailing whitespace.
public protocol TextBeforeCursorWriting: AnyObject {
    /// Validate the field and original text, and check isContextCurrent before each edit.
    /// Complete once on the calling queue. Report true only after confirming the change.
    func replaceTextBeforeCursor(
        _ original: String,
        with replacement: String,
        isContextCurrent: @escaping () -> Bool,
        completion: @escaping (Bool) -> Void
    )
}

public protocol TrackedTextReplacing: AnyObject {
    var isBusy: Bool { get }

    @discardableResult
    func replaceTrackedText(
        scope: TextConversionScope,
        transform: @escaping (String) -> TextTransformation?,
        completion: @escaping (TextReplacementResult) -> Void
    ) -> Bool
}
