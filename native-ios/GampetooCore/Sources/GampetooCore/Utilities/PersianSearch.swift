import Foundation

/// Exact port of `src/utils/persianSearch.ts` for consistent Persian search
/// across foods and exercises.
public enum PersianSearch {
    public static func normalizeFa(_ value: String) -> String {
        let replaced = value
            .replacingOccurrences(of: "ي", with: "ی")
            .replacingOccurrences(of: "ك", with: "ک")
            .replacingOccurrences(of: "\u{200c}", with: " ")
        let collapsed = replaced
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return collapsed.lowercased()
    }

    public static func matchesWordPrefix(name: String, query: String) -> Bool {
        let normalizedQuery = normalizeFa(query)
        let queryWords = normalizedQuery.split(separator: " ").map(String.init)
        guard !queryWords.isEmpty else { return false }

        let normalizedName = normalizeFa(name)
        let nameWords = normalizedName
            .split(separator: " ")
            .map { stripLeadingPunctuation(String($0)) }

        guard queryWords.count <= nameWords.count else { return false }

        let leadingCount = queryWords.count - 1
        let lastQueryWord = queryWords[leadingCount]

        for start in 0...(nameWords.count - queryWords.count) {
            var leadingMatches = true
            for offset in 0..<leadingCount {
                if nameWords[start + offset] != queryWords[offset] {
                    leadingMatches = false
                    break
                }
            }
            if leadingMatches && nameWords[start + leadingCount].hasPrefix(lastQueryWord) {
                return true
            }
        }
        return false
    }

    private static func stripLeadingPunctuation(_ word: String) -> String {
        var idx = word.startIndex
        while idx < word.endIndex {
            let scalar = word[idx].unicodeScalars.first!
            if CharacterSet.letters.contains(scalar) || CharacterSet.decimalDigits.contains(scalar) {
                break
            }
            idx = word.index(after: idx)
        }
        return String(word[idx...])
    }
}
