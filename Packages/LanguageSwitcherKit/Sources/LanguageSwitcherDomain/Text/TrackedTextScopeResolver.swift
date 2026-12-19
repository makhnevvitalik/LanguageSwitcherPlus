// SPDX-FileCopyrightText: 2026 Vitalik Makhnev
// SPDX-License-Identifier: MIT AND LicenseRef-Commons-Clause-1.0

public struct TrackedTextReplacementSlice: Equatable, Sendable {
    public let textToTransform: String
    public let trailingText: String

    public init(
        textToTransform: String,
        trailingText: String
    ) {
        self.textToTransform = textToTransform
        self.trailingText = trailingText
    }

    public var deletedCharacterCount: Int {
        textToTransform.count + trailingText.count
    }
}

public enum TrackedTextScopeResolver {
    public static func resolve(
        text: String,
        scope: TextConversionScope
    ) -> TrackedTextReplacementSlice? {
        guard !text.isEmpty else { return nil }

        switch scope {
        case .typedText:
            return TrackedTextReplacementSlice(
                textToTransform: text,
                trailingText: ""
            )

        case .lastWord:
            return resolveLastWord(in: text)

        case .selectionOnly:
            return nil
        }
    }

    private static func resolveLastWord(
        in text: String
    ) -> TrackedTextReplacementSlice? {
        var contentEnd = text.endIndex
        while contentEnd > text.startIndex {
            let previous = text.index(before: contentEnd)
            guard text[previous].isWhitespace else { break }
            contentEnd = previous
        }
        guard contentEnd > text.startIndex else { return nil }

        var wordStart = contentEnd
        while wordStart > text.startIndex {
            let previous = text.index(before: wordStart)
            guard !text[previous].isWhitespace else { break }
            wordStart = previous
        }

        return TrackedTextReplacementSlice(
            textToTransform: String(text[wordStart..<contentEnd]),
            trailingText: String(text[contentEnd...])
        )
    }
}
