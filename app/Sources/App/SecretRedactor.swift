import Foundation

enum SecretRedactor {
    static func redact(
        _ input: String,
        knownSecrets: [String] = []
    ) -> String {
        var output = input

        for secret in knownSecrets where secret.count >= 4 {
            output = output.replacingOccurrences(of: secret, with: "[REDACTED]")
        }

        output = redactPattern(
            in: output,
            pattern: "(?i)(api[_-]?key\\s*[:=]\\s*)([^\\s\"']+)"
        )
        output = redactPattern(
            in: output,
            pattern: "(?i)(bearer\\s+)([^\\s\"']+)"
        )

        return output
    }

    private static func redactPattern(in input: String, pattern: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return input
        }

        let range = NSRange(location: 0, length: (input as NSString).length)
        let matches = regex.matches(in: input, range: range)
        guard !matches.isEmpty else {
            return input
        }

        let mutable = NSMutableString(string: input)
        for match in matches.reversed() where match.numberOfRanges >= 3 {
            let secretRange = match.range(at: 2)
            if secretRange.location != NSNotFound {
                mutable.replaceCharacters(in: secretRange, with: "[REDACTED]")
            }
        }

        return String(mutable)
    }
}
