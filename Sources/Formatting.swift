import Foundation

struct DictionaryEntry: Codable, Identifiable, Equatable {
    var id = UUID()
    var spoken: String
    var written: String
}

struct Formatting {
    var removeFillers = true
    var voiceBreaks = true
    var entries: [DictionaryEntry] = []

    func forLanguage(_ language: SpeechLanguage) -> Formatting {
        language.isEnglish ? self : Formatting(removeFillers: false, voiceBreaks: false, entries: entries)
    }

    var vocabulary: String {
        String(entries.map(\.written).joined(separator: ", ").prefix(2000))
    }

    func apply(_ transcript: String) -> String {
        var result = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        if removeFillers {
            result = result.replacingOccurrences(
                of: #"(?i)(?<![\p{L}\p{N}_'’-])(?:u+h+|u+m+|e+rm+)(?![\p{L}\p{N}_'’-])[,.:;!?…]*[ \t]*"#,
                with: "", options: .regularExpression)
            result = result.replacingOccurrences(of: #"[ \t]+([,.!?])"#, with: "$1", options: .regularExpression)
            if !result.isEmpty, result.first?.isLowercase == true, transcript.first?.isUppercase == true {
                result.replaceSubrange(...result.startIndex, with: result.prefix(1).uppercased())
            }
        }
        if voiceBreaks {
            for (command, separator) in [("new paragraph", "\n\n"), ("new line", "\n")] {
                result = result.replacingOccurrences(
                    of: "(?i)[ \\t]*,?[ \\t]*\\b" + command + "\\b[,.!?…]*[ \\t]*",
                    with: separator, options: .regularExpression)
            }
        }
        // One pass, longest phrase first. Never feed a replacement back into the dictionary.
        let rules = entries.filter { !$0.spoken.isEmpty }.sorted { $0.spoken.count > $1.spoken.count }
        if !rules.isEmpty {
            let pattern = rules.map { NSRegularExpression.escapedPattern(for: $0.spoken) }.joined(separator: "|")
            if let regex = try? NSRegularExpression(pattern: #"(?<![\p{L}\p{N}_])(?:"# + pattern + #")(?![\p{L}\p{N}_])"#, options: .caseInsensitive) {
                let original = result as NSString
                let output = NSMutableString(string: result)
                for match in regex.matches(in: result, range: NSRange(location: 0, length: original.length)).reversed() {
                    let phrase = original.substring(with: match.range)
                    if let rule = rules.first(where: { $0.spoken.caseInsensitiveCompare(phrase) == .orderedSame }) {
                        output.replaceCharacters(in: match.range, with: rule.written)
                    }
                }
                result = output as String
            }
        }
        return result.trimmingCharacters(in: .whitespaces)
    }
}
