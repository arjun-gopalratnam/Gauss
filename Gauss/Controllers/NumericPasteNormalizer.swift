import Foundation

/// Normalizes numeric clipboard data without changing typed calculation syntax.
enum NumericPasteNormalizer {
    private static let numberPattern = #"[+-]?(?:(?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]*)?|\.[0-9]+)(?:[eE][+-]?[0-9]+)?"#
    private static let number = try! NSRegularExpression(pattern: "^(?:" + numberPattern + ")$")
    private static let unsignedNumber = try! NSRegularExpression(
        pattern: #"(?:(?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]*)?|\.[0-9]+)(?:[eE][+-]?[0-9]+)?"#
    )

    static func normalize(_ pasted: String, insideParentheses: Bool = false) -> String {
        // A pasted expression/list already declares its own comma semantics.
        guard !pasted.contains("("), !pasted.contains(")"), !pasted.contains("\"") else { return pasted }
        let fields = pasted.components(separatedBy: CharacterSet(charactersIn: " \t"))
            .filter { !$0.isEmpty }
        let isNumericList = fields.count > 1 && fields.allSatisfy(isNumber)
        if insideParentheses && pasted.contains(",") {
            // A tab-separated row explicitly identifies column values, so its
            // grouping commas can be removed even inside an existing call.
            guard pasted.contains("\t"), isNumericList else { return pasted }
            return fields.map { $0.replacingOccurrences(of: ",", with: "") }.joined(separator: ",")
        }

        // Preserve document rows, including their original newline characters.
        if pasted.contains("\n") || pasted.contains("\r") {
            var output = ""
            var line = ""
            for character in pasted {
                if character.isNewline {
                    output += normalizedArithmetic(line) ?? line
                    output.append(character)
                    line = ""
                } else {
                    line.append(character)
                }
            }
            return output + (normalizedArithmetic(line) ?? line)
        }

        // Tabs are an explicit column delimiter. For spaces, prefer an existing
        // valid calculation (e.g. "1 -2") over guessing it is a two-value list.
        if isNumericList && (pasted.contains("\t") || normalizedArithmetic(pasted) == nil) {
            let values = fields.map { $0.replacingOccurrences(of: ",", with: "") }.joined(separator: ",")
            return insideParentheses ? values : "(" + values + ")"
        }
        return normalizedArithmetic(pasted) ?? pasted
    }

    /// Work out context at the beginning of the replacement, excluding the
    /// selected content. This also keeps text pasted into a quoted string literal.
    static func normalize(_ pasted: String, in document: String, replacing range: NSRange) -> String {
        let text = document as NSString
        guard range.location <= text.length, range.length <= text.length - range.location else { return pasted }
        let prefix = text.substring(to: range.location)
        var depth = 0
        var quoted = false
        var escaped = false
        for character in prefix {
            if character.isNewline { depth = 0; quoted = false; escaped = false; continue }
            if escaped { escaped = false; continue }
            if character == "\\" && quoted { escaped = true; continue }
            if character == "\"" { quoted.toggle(); continue }
            if !quoted {
                if character == "(" { depth += 1 }
                if character == ")" { depth = max(0, depth - 1) }
            }
        }
        guard !quoted else { return pasted }
        return normalize(pasted, insideParentheses: depth > 0)
    }

    private static func isNumber(_ input: String) -> Bool {
        let range = NSRange(input.startIndex..., in: input)
        return number.firstMatch(in: input, range: range)?.range == range
    }

    /// Only normalize complete numeric arithmetic; never rewrite prose, units,
    /// malformed comma groups, or adjacent numbers that are not arithmetic.
    private static func normalizedArithmetic(_ input: String) -> String? {
        let text = input as NSString
        var cursor = 0
        var expectsNumber = true
        var sawNumber = false
        var output = ""
        while cursor < text.length {
            let scalar = text.character(at: cursor)
            if scalar == 32 || scalar == 9 {
                output += text.substring(with: NSRange(location: cursor, length: 1))
                cursor += 1
                continue
            }
            if expectsNumber {
                if scalar == 43 || scalar == 45 {
                    output += text.substring(with: NSRange(location: cursor, length: 1))
                    cursor += 1
                    continue
                }
                let remaining = NSRange(location: cursor, length: text.length - cursor)
                guard let match = unsignedNumber.firstMatch(in: input, options: .anchored, range: remaining) else { return nil }
                output += text.substring(with: match.range).replacingOccurrences(of: ",", with: "")
                cursor = NSMaxRange(match.range)
                expectsNumber = false
                sawNumber = true
            } else if scalar == 37 { // Percentage suffix.
                output += "%"
                cursor += 1
                // A second percent suffix is not valid numeric arithmetic.
                if cursor < text.length && text.character(at: cursor) == 37 { return nil }
            } else if [43, 45, 42, 47, 94].contains(Int(scalar)) {
                output += text.substring(with: NSRange(location: cursor, length: 1))
                cursor += 1
                expectsNumber = true
            } else {
                return nil
            }
        }
        return sawNumber && !expectsNumber ? output : nil
    }
}
