// SPDX-FileCopyrightText: 2026 Vitalik Makhnev
// SPDX-License-Identifier: MIT AND LicenseRef-Commons-Clause-1.0

import Foundation
import LanguageSwitcherDomain

public struct LanguageAwareLayoutConversion: Equatable, Sendable {
    public let text: String
    public let targetInputSourceID: String

    public init(text: String, targetInputSourceID: String) {
        self.text = text
        self.targetInputSourceID = targetInputSourceID
    }
}

public enum LexiconLanguageResolver {
    public static func languageCode(for localeIdentifier: String?) -> String? {
        guard let localeIdentifier, !localeIdentifier.isEmpty else { return nil }
        let normalized = localeIdentifier
            .replacingOccurrences(of: "-", with: "_")
            .lowercased()
        if normalized == "pt_br" || normalized.hasPrefix("pt_br_") {
            return "pt_br"
        }
        return normalized.split(separator: "_").first.map(String.init)
    }
}

public protocol AutomaticLayoutConverting: AnyObject {
    func supportsConversion(_ source: InputSource) -> Bool

    func convert(
        _ text: String,
        current: InputSource?,
        availableInputSources: [InputSource],
        targetInputSourceID: String?
    ) -> LanguageAwareLayoutConversion?
}

public final class LanguageAwareLayoutConverter: AutomaticLayoutConverting {
    private let keyboardLayoutProvider: any KeyboardLayoutProvider
    private let frequencyProvider: any WordFrequencyProviding
    private let spellingChecker: any WordSpellingChecking

    public init(
        keyboardLayoutProvider: any KeyboardLayoutProvider,
        frequencyProvider: any WordFrequencyProviding,
        spellingChecker: any WordSpellingChecking
    ) {
        self.keyboardLayoutProvider = keyboardLayoutProvider
        self.frequencyProvider = frequencyProvider
        self.spellingChecker = spellingChecker
    }

    public func supportsConversion(_ source: InputSource) -> Bool {
        supportedCharacters(for: source) != nil
    }

    private func supportedCharacters(for source: InputSource) -> Set<Character>? {
        guard source.supportsTextConversion,
              let language = LexiconLanguageResolver.languageCode(for: source.localeIdentifier),
              frequencyProvider.supports(languageCode: language),
              let characters = keyboardLayoutProvider.characters(inputSourceID: source.id),
              !characters.isEmpty else { return nil }
        return characters
    }

    public func convert(
        _ text: String,
        current: InputSource?,
        availableInputSources: [InputSource],
        targetInputSourceID: String? = nil
    ) -> LanguageAwareLayoutConversion? {
        let sourceCharacters = Dictionary(uniqueKeysWithValues: availableInputSources.compactMap { source in
            supportedCharacters(for: source).map { (source.id, $0) }
        })
        let supportedInputSources = availableInputSources.filter {
            sourceCharacters[$0.id] != nil
        }
        guard supportedInputSources.count > 1 else { return nil }

        let orderedSources = currentFirst(current, in: supportedInputSources)
        var maps: [Direction: KeyboardLayoutMap?] = [:]
        var convertedText = ""
        var lastChangedInputSourceID: String?

        for fragment in fragments(in: text) {
            guard !fragment.isWhitespace else {
                convertedText += fragment.text
                continue
            }

            guard let sourceID = detectSource(
                of: fragment.text, in: orderedSources, sourceCharacters: sourceCharacters
            ), let targetID = targetInputSourceID ?? InputSourceCycle.next(
                after: sourceID, in: supportedInputSources
            )?.id, targetID != sourceID, sourceCharacters[targetID] != nil else {
                convertedText += fragment.text
                continue
            }
            let direction = Direction(from: sourceID, to: targetID)
            if maps[direction] == nil {
                // Cache missing maps as well, only for this conversion.
                maps.updateValue(keyboardLayoutProvider.map(from: sourceID, to: targetID), forKey: direction)
            }
            let result = maps[direction].flatMap { $0 }.map {
                KeyboardLayoutConverter.convert(fragment.text, using: $0)
            } ?? fragment.text
            convertedText += result
            if result != fragment.text { lastChangedInputSourceID = targetID }
        }

        guard convertedText != text, let lastChangedInputSourceID else { return nil }
        return LanguageAwareLayoutConversion(
            text: convertedText,
            targetInputSourceID: lastChangedInputSourceID
        )
    }

    private func detectSource(
        of fragment: String,
        in orderedSources: [InputSource],
        sourceCharacters: [String: Set<Character>]
    ) -> String? {
        var candidates: [LayoutConversionCandidate] = []

        for source in orderedSources {
            guard let sourceCharacterSet = sourceCharacters[source.id] else { continue }
            candidates.append(
                candidate(
                    text: fragment,
                    inputSource: source,
                    characterCoverageScore: fragment.reduce(into: 0) { count, character in
                        if sourceCharacterSet.contains(character) {
                            count += 1
                        }
                    }
                )
            )
        }

        return LayoutConversionCandidateSelector.best(in: candidates)?.inputSourceID
    }

    private func candidate(
        text: String,
        inputSource: InputSource,
        characterCoverageScore: Int
    ) -> LayoutConversionCandidate {
        let languageCode = LexiconLanguageResolver.languageCode(for: inputSource.localeIdentifier)
        guard let languageCode,
              frequencyProvider.supports(languageCode: languageCode),
              let word = lexicalWord(in: text, localeIdentifier: inputSource.localeIdentifier) else {
            return LayoutConversionCandidate(
                inputSourceID: inputSource.id,
                characterCoverageScore: characterCoverageScore,
                spellingScore: 0,
                frequencyScore: 0
            )
        }

        return LayoutConversionCandidate(
            inputSourceID: inputSource.id,
            characterCoverageScore: characterCoverageScore,
            spellingScore: spellingChecker.isCorrectlySpelled(
                word,
                languageCode: languageCode
            ) ? 1 : 0,
            frequencyScore: frequencyProvider.normalizedFrequency(
                of: word,
                languageCode: languageCode
            ) ?? 0
        )
    }

    private func currentFirst(
        _ current: InputSource?,
        in inputSources: [InputSource]
    ) -> [InputSource] {
        guard let current, let currentIndex = inputSources.firstIndex(where: { $0.id == current.id }),
              currentIndex != inputSources.startIndex else {
            return inputSources
        }
        var result = inputSources
        result.insert(result.remove(at: currentIndex), at: result.startIndex)
        return result
    }

    private func lexicalWord(in text: String, localeIdentifier: String?) -> String? {
        let joiners = CharacterSet(charactersIn: "'’‘ʼ-‐‑‒–—―")
        var scalars = text.unicodeScalars.filter {
            CharacterSet.alphanumerics.contains($0) || joiners.contains($0)
        }
        while let first = scalars.first, joiners.contains(first) {
            scalars.removeFirst()
        }
        while let last = scalars.last, joiners.contains(last) {
            scalars.removeLast()
        }
        guard !scalars.isEmpty else { return nil }
        return String(String.UnicodeScalarView(scalars)).lowercased(
            with: Locale(identifier: localeIdentifier ?? "en")
        )
    }

    private func fragments(in text: String) -> [TextFragment] {
        var fragments: [TextFragment] = []
        var current = ""
        var currentIsWhitespace: Bool?

        for character in text {
            let isWhitespace = character.isWhitespace
            if let currentIsWhitespace, currentIsWhitespace != isWhitespace {
                fragments.append(TextFragment(text: current, isWhitespace: currentIsWhitespace))
                current = ""
            }
            current += String(character)
            currentIsWhitespace = isWhitespace
        }
        if let currentIsWhitespace {
            fragments.append(TextFragment(text: current, isWhitespace: currentIsWhitespace))
        }
        return fragments
    }
}

private struct TextFragment {
    let text: String
    let isWhitespace: Bool
}

private struct Direction: Hashable {
    let from: String
    let to: String
}
