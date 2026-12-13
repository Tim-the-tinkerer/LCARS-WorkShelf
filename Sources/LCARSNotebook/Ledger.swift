import Foundation

struct LedgerExpression: Equatable {
    let source: String
    let value: Decimal
}

struct LedgerSummary: Equatable {
    let amounts: [Decimal]
    let expressions: [LedgerExpression]

    var values: [Decimal] { amounts + expressions.map(\.value) }
    var count: Int { values.count }
    var total: Decimal { values.reduce(0, +) }

    var formattedTotal: String { Ledger.format(total) }

    var isSingleResult: Bool { amounts.isEmpty && expressions.count == 1 }
}

enum Ledger {
    private static let trailingPattern: NSRegularExpression = {
        try! NSRegularExpression(
            pattern: #"^(?:[-*+]\s+|\d+\.\s+)?(.+?)\s+(\$?-?\d{1,6}(?:,\d{3})*(?:\.\d{1,8})?)\s*$"#
        )
    }()

    static func summary(of source: String) -> LedgerSummary? {
        var amounts: [Decimal] = []
        var expressions: [LedgerExpression] = []
        var inFence = false

        for raw in source.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") {
                inFence.toggle()
                continue
            }
            if inFence || line.isEmpty || line.hasPrefix("#") || line.hasPrefix("![") {
                continue
            }
            if isTotalLabel(line) { continue }
            if line.range(of: #"\d{4}-\d{2}-\d{2}"#, options: .regularExpression) != nil {
                continue
            }
            if line.localizedCaseInsensitiveContains("stardate") { continue }

            if let expression = expression(in: line) {
                expressions.append(expression)
                continue
            }
            if let value = trailingAmount(in: line) ?? bareAmount(in: line) {
                amounts.append(value)
            }
        }

        let summary = LedgerSummary(amounts: amounts, expressions: expressions)
        if summary.expressions.isEmpty && summary.amounts.count < 2 { return nil }
        if summary.count == 0 { return nil }
        return summary
    }

    static func format(_ value: Decimal) -> String {
        var rounded = Decimal()
        var input = value
        NSDecimalRound(&rounded, &input, 8, .plain)
        let number = NSDecimalNumber(decimal: rounded)
        if rounded == Decimal(number.intValue), abs(number.doubleValue) < 1_000_000_000 {
            return "\(number.intValue)"
        }
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 8
        formatter.usesGroupingSeparator = false
        return formatter.string(from: number) ?? String(describing: rounded)
    }

    // MARK: - Line kinds

    private static func expression(in line: String) -> LedgerExpression? {
        let trimmed = stripListPrefix(line)
        guard looksLikeExpression(trimmed) else { return nil }
        guard let value = MathEval.evaluate(trimmed) else { return nil }
        return LedgerExpression(source: trimmed, value: value)
    }

    private static func trailingAmount(in line: String) -> Decimal? {
        let range = NSRange(line.startIndex..., in: line)
        guard let match = trailingPattern.firstMatch(in: line, range: range),
              let labelRange = Range(match.range(at: 1), in: line),
              let valueRange = Range(match.range(at: 2), in: line) else {
            return nil
        }
        let label = String(line[labelRange]).trimmingCharacters(in: .whitespaces)
        if isTotalLabel(label) { return nil }
        if !label.contains(where: { $0.isLetter }) { return nil }
        return parseNumber(String(line[valueRange]))
    }

    private static func bareAmount(in line: String) -> Decimal? {
        let trimmed = stripListPrefix(line)
        guard let value = parseNumber(trimmed) else { return nil }
        if isLikelyYear(value) { return nil }
        return value
    }

    private static func looksLikeExpression(_ line: String) -> Bool {
        let compact = line.replacingOccurrences(of: " ", with: "")
        guard compact.count >= 3 else { return false }
        let allowed = CharacterSet(charactersIn: "0123456789.+-*/×÷−^()%xX ")
        guard line.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return false }
        return hasBinaryOperator(compact)
    }

    private static func hasBinaryOperator(_ compact: String) -> Bool {
        var previousWasValue = false
        var index = compact.startIndex
        while index < compact.endIndex {
            let ch = compact[index]
            if ch.isNumber || ch == "." {
                previousWasValue = true
            } else if ch == "(" {
                previousWasValue = false
            } else if "+*/×÷^%xX".contains(ch) || (ch == "-" || ch == "−") && previousWasValue {
                return true
            } else if ch == ")" {
                previousWasValue = true
            }
            index = compact.index(after: index)
        }
        return false
    }

    private static func parseNumber(_ raw: String) -> Decimal? {
        var token = raw.trimmingCharacters(in: .whitespaces)
        if token.hasPrefix("$") { token.removeFirst() }
        token = token.replacingOccurrences(of: ",", with: "")
        guard !token.isEmpty else { return nil }
        if token.filter({ $0 == "." }).count > 1 { return nil }
        if token.contains(where: { $0 != "." && $0 != "-" && !$0.isNumber }) { return nil }
        return Decimal(string: token, locale: Locale(identifier: "en_US_POSIX"))
    }

    private static func isLikelyYear(_ value: Decimal) -> Bool {
        let number = NSDecimalNumber(decimal: value)
        guard value == Decimal(number.intValue) else { return false }
        let year = number.intValue
        return (1900...2099).contains(year)
    }

    private static func stripListPrefix(_ line: String) -> String {
        if let range = line.range(of: #"^([-*+]\s+|\d+\.\s+)"#, options: .regularExpression) {
            return String(line[range.upperBound...]).trimmingCharacters(in: .whitespaces)
        }
        return line
    }

    private static func isTotalLabel(_ text: String) -> Bool {
        let head = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { $0 == ":" || $0 == "=" || $0.isWhitespace })
            .first.map(String.init)?
            .lowercased() ?? ""
        return ["total", "sum", "grand", "subtotal", "result", "calc"].contains(head)
    }
}

enum MathEval {
    static func evaluate(_ source: String) -> Decimal? {
        var parser = Parser(source: source)
        guard let value = parser.expression() else { return nil }
        parser.skipWhitespace()
        return parser.atEnd ? value : nil
    }

    private struct Parser {
        let chars: [Character]
        var index = 0

        var atEnd: Bool { index >= chars.count }

        init(source: String) {
            chars = Array(source)
        }

        mutating func expression() -> Decimal? {
            guard var left = term() else { return nil }
            while true {
                skipWhitespace()
                if match("+") {
                    guard let right = term() else { return nil }
                    left += right
                } else if match("-") || match("−") {
                    guard let right = term() else { return nil }
                    left -= right
                } else {
                    return left
                }
            }
        }

        mutating func term() -> Decimal? {
            guard var left = power() else { return nil }
            while true {
                skipWhitespace()
                if match("*") || match("×") || matchImplicitX() {
                    guard let right = power() else { return nil }
                    left *= right
                } else if match("/") || match("÷") {
                    guard let right = power(), right != 0 else { return nil }
                    left /= right
                } else {
                    return left
                }
            }
        }

        mutating func power() -> Decimal? {
            guard let base = unary() else { return nil }
            skipWhitespace()
            if match("^") {
                guard let exponent = power() else { return nil }
                return pow(base, exponent)
            }
            return base
        }

        mutating func unary() -> Decimal? {
            skipWhitespace()
            if match("-") || match("−") {
                guard let value = unary() else { return nil }
                return -value
            }
            return primary()
        }

        mutating func primary() -> Decimal? {
            skipWhitespace()
            if match("(") {
                guard let value = expression() else { return nil }
                skipWhitespace()
                guard match(")") else { return nil }
                return applyPercent(value)
            }
            guard let value = number() else { return nil }
            return applyPercent(value)
        }

        mutating func applyPercent(_ value: Decimal) -> Decimal {
            skipWhitespace()
            if match("%") {
                return value / 100
            }
            return value
        }

        mutating func number() -> Decimal? {
            skipWhitespace()
            let start = index
            if peek() == "." || peek()?.isNumber == true {
                if peek()?.isNumber == true {
                    while peek()?.isNumber == true { advance() }
                }
                if peek() == "." {
                    advance()
                    while peek()?.isNumber == true { advance() }
                }
            }
            guard index > start else { return nil }
            let token = String(chars[start..<index])
            return Decimal(string: token, locale: Locale(identifier: "en_US_POSIX"))
        }

        mutating func match(_ symbol: Character) -> Bool {
            skipWhitespace()
            guard peek() == symbol else { return false }
            advance()
            return true
        }

        mutating func matchImplicitX() -> Bool {
            skipWhitespace()
            guard peek() == "x" || peek() == "X" else { return false }
            let next = peek(offset: 1)
            guard next == nil || next == "(" || next == "." || next?.isNumber == true else { return false }
            advance()
            return true
        }

        func peek(offset: Int = 0) -> Character? {
            let position = index + offset
            guard position >= 0, position < chars.count else { return nil }
            return chars[position]
        }

        mutating func advance() {
            if !atEnd { index += 1 }
        }

        mutating func skipWhitespace() {
            while peek()?.isWhitespace == true { advance() }
        }
    }

    private static func pow(_ base: Decimal, _ exponent: Decimal) -> Decimal? {
        let expNumber = NSDecimalNumber(decimal: exponent)
        guard exponent == Decimal(expNumber.intValue) else { return nil }
        let power = expNumber.intValue
        if power == 0 { return 1 }
        if power < 0 {
            guard base != 0 else { return nil }
            var result: Decimal = 1
            for _ in 0..<abs(power) { result *= base }
            return 1 / result
        }
        var result: Decimal = 1
        for _ in 0..<power { result *= base }
        return result
    }
}
