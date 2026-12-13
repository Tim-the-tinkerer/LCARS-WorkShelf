import LCARSChronometry
import AppKit
import Combine
import Foundation

enum AngleMode: String, CaseIterable {
    case degrees = "DEG"
    case radians = "RAD"
}

enum BinaryOp: String {
    case add
    case subtract
    case multiply
    case divide
    case power
    case root

    var symbol: String {
        switch self {
        case .add: return "+"
        case .subtract: return "−"
        case .multiply: return "×"
        case .divide: return "÷"
        case .power: return "^"
        case .root: return "√"
        }
    }
}

struct HistoryItem: Identifiable, Equatable {
    let id = UUID()
    let expression: String
    let result: String
    let value: Double
}

enum CalcError: Error, Equatable {
    case divideByZero
    case domain
    case overflow
    case invalid

    var message: String {
        switch self {
        case .divideByZero: return "DIVIDE BY ZERO"
        case .domain: return "DOMAIN ERROR"
        case .overflow: return "OVERFLOW"
        case .invalid: return "INVALID INPUT"
        }
    }

    var status: String {
        switch self {
        case .divideByZero: return "RED ALERT — DIVIDE BY ZERO"
        case .domain: return "RED ALERT — DOMAIN ERROR"
        case .overflow: return "YELLOW ALERT — OVERFLOW"
        case .invalid: return "YELLOW ALERT — INVALID INPUT"
        }
    }
}

@MainActor
final class CalculatorModel: ObservableObject {
    @Published var display: String = "0"
    @Published var expression: String = ""
    @Published var history: [HistoryItem] = []
    @Published var memory: Double = 0
    @Published var hasMemory = false
    @Published var isError = false
    @Published var errorKind: CalcError?
    @Published var scientific: Bool
    @Published var secondFunctions = false
    @Published var angleMode: AngleMode
    @Published var showHistory: Bool
    @Published var status: String = "OPS READY"
    @Published var copiedFlash = false
    @Published var stardateText = Stardate.tngDigits()
    @Published var earthTimeText = Stardate.earthTime()

    private var currentValue: Double = 0
    private var storedValue: Double?
    private var pendingOp: BinaryOp?
    private var entering = true
    private var displayIsResult = false
    private var lastBinary: (op: BinaryOp, rhs: Double)?
    private var statusResetTask: Task<Void, Never>?
    private var copyResetTask: Task<Void, Never>?

    private static let scientificKey = "lcarsCalculator.scientific"
    private static let angleKey = "lcarsCalculator.angleMode"
    private static let historyKey = "lcarsCalculator.showHistory"

    init() {
        let defaults = StationPreferences.defaults
        if defaults.object(forKey: Self.scientificKey) == nil {
            self.scientific = true
        } else {
            self.scientific = defaults.bool(forKey: Self.scientificKey)
        }
        if let raw = defaults.string(forKey: Self.angleKey),
           let mode = AngleMode(rawValue: raw) {
            self.angleMode = mode
        } else {
            self.angleMode = .degrees
        }
        if defaults.object(forKey: Self.historyKey) == nil {
            self.showHistory = true
        } else {
            self.showHistory = defaults.bool(forKey: Self.historyKey)
        }
    }

    // MARK: - Settings

    func setScientific(_ value: Bool) {
        scientific = value
        if !value { secondFunctions = false }
        StationPreferences.defaults.set(value, forKey: Self.scientificKey)
    }

    func setAngleMode(_ mode: AngleMode) {
        angleMode = mode
        StationPreferences.defaults.set(mode.rawValue, forKey: Self.angleKey)
        flashStatus(mode == .degrees ? "ANGLE — DEGREES" : "ANGLE — RADIANS")
    }

    func setShowHistory(_ value: Bool) {
        showHistory = value
        StationPreferences.defaults.set(value, forKey: Self.historyKey)
    }

    func toggleSecond() {
        secondFunctions.toggle()
        flashStatus(secondFunctions ? "SECONDARY FUNCTIONS" : "PRIMARY FUNCTIONS")
    }

    // MARK: - Input

    func inputDigit(_ raw: String) {
        if isError { allClear() }
        if raw == "." {
            if entering || displayIsResult {
                display = "0."
                entering = false
                displayIsResult = false
                currentValue = 0
                return
            }
            if display.contains(".") { return }
            display += "."
            return
        }

        guard raw.count == 1, raw.first?.isNumber == true else { return }

        if entering || displayIsResult {
            display = raw
            entering = false
            displayIsResult = false
        } else {
            let digits = display.filter(\.isNumber).count
            if digits >= 16 { return }
            if display == "0" {
                display = raw
            } else if display == "-0" {
                display = "-" + raw
            } else {
                display += raw
            }
        }
        currentValue = Double(display) ?? 0
        refreshExpression()
    }

    func inputOp(_ op: BinaryOp) {
        if isError { return }

        if pendingOp != nil, entering, storedValue != nil, !displayIsResult {
            pendingOp = op
            lastBinary = nil
            refreshExpression()
            return
        }

        if let pending = pendingOp, let left = storedValue, !entering {
            switch applyBinary(pending, left, currentValue) {
            case .success(let result):
                storedValue = result
                currentValue = result
                display = DisplayFormat.string(from: result)
            case .failure(let error):
                raise(error)
                return
            }
        } else {
            storedValue = currentValue
        }

        pendingOp = op
        entering = true
        displayIsResult = false
        lastBinary = nil
        refreshExpression()
        flashStatus("OP \(op.symbol)")
    }

    func equals() {
        if isError { return }

        if let op = pendingOp, let left = storedValue {
            let rhs = currentValue
            switch applyBinary(op, left, rhs) {
            case .success(let result):
                commit(result, expression: "\(DisplayFormat.string(from: left)) \(op.symbol) \(DisplayFormat.string(from: rhs))")
                lastBinary = (op, rhs)
                storedValue = nil
                pendingOp = nil
                entering = true
                displayIsResult = true
                expression = ""
                flashStatus("RESULT")
            case .failure(let error):
                raise(error)
            }
            return
        }

        if let last = lastBinary, displayIsResult {
            let left = currentValue
            switch applyBinary(last.op, left, last.rhs) {
            case .success(let result):
                commit(result, expression: "\(DisplayFormat.string(from: left)) \(last.op.symbol) \(DisplayFormat.string(from: last.rhs))")
                flashStatus("REPEAT OP")
            case .failure(let error):
                raise(error)
            }
        }
    }

    func percent() {
        if isError { return }
        if let op = pendingOp, let left = storedValue {
            switch op {
            case .add, .subtract:
                currentValue = left * currentValue / 100.0
            case .multiply, .divide, .power, .root:
                currentValue = currentValue / 100.0
            }
        } else {
            currentValue = currentValue / 100.0
        }
        display = DisplayFormat.string(from: currentValue)
        entering = true
        displayIsResult = false
        refreshExpression()
        flashStatus("PERCENT")
    }

    func toggleSign() {
        if isError { return }
        if entering || displayIsResult {
            currentValue = -currentValue
            display = DisplayFormat.string(from: currentValue)
        } else if display.hasPrefix("-") {
            display.removeFirst()
            currentValue = Double(display) ?? 0
        } else if display != "0" && display != "0." {
            display = "-" + display
            currentValue = Double(display) ?? 0
        } else {
            currentValue = -currentValue
            display = DisplayFormat.string(from: currentValue)
        }
    }

    func backspace() {
        if isError {
            allClear()
            return
        }
        guard !entering, !displayIsResult else { return }
        if display.count <= 1 || display == "-0" || (display.hasPrefix("-") && display.count == 2) {
            display = "0"
            currentValue = 0
            entering = true
            return
        }
        display.removeLast()
        if display == "-" || display.isEmpty {
            display = "0"
            currentValue = 0
            entering = true
            return
        }
        currentValue = Double(display) ?? 0
    }

    func clearEntry() {
        if isError {
            allClear()
            return
        }
        display = "0"
        currentValue = 0
        entering = true
        displayIsResult = false
        flashStatus("ENTRY CLEARED")
    }

    func allClear() {
        display = "0"
        expression = ""
        currentValue = 0
        storedValue = nil
        pendingOp = nil
        lastBinary = nil
        entering = true
        displayIsResult = false
        isError = false
        errorKind = nil
        secondFunctions = false
        flashStatus("ALL CLEAR")
    }

    func clearHistory() {
        history.removeAll()
        flashStatus("LOG PURGED")
    }

    func recallHistory(_ item: HistoryItem) {
        if isError { allClear() }
        currentValue = item.value
        display = DisplayFormat.string(from: item.value)
        entering = true
        displayIsResult = true
        flashStatus("RECALLED FROM LOG")
    }

    // MARK: - Memory

    func memoryClear() {
        memory = 0
        hasMemory = false
        flashStatus("MEMORY CLEAR")
    }

    func memoryRecall() {
        if isError { allClear() }
        currentValue = memory
        display = DisplayFormat.string(from: memory)
        entering = true
        displayIsResult = true
        flashStatus("MEMORY RECALL")
    }

    func memoryAdd() {
        if isError { return }
        memory += currentValue
        hasMemory = true
        entering = true
        flashStatus("MEMORY ADD")
    }

    func memorySubtract() {
        if isError { return }
        memory -= currentValue
        hasMemory = true
        entering = true
        flashStatus("MEMORY SUBTRACT")
    }

    // MARK: - Constants & unary

    func inputPi() { inputConstant(.pi, label: "π") }
    func inputE() { inputConstant(Darwin.M_E, label: "e") }

    func applySin() { applyUnary(secondFunctions ? "ASIN" : "SIN", secondFunctions ? asinFn : sinFn) }
    func applyCos() { applyUnary(secondFunctions ? "ACOS" : "COS", secondFunctions ? acosFn : cosFn) }
    func applyTan() { applyUnary(secondFunctions ? "ATAN" : "TAN", secondFunctions ? atanFn : tanFn) }
    func applyLn() { applyUnary(secondFunctions ? "eˣ" : "LN", secondFunctions ? expFn : lnFn) }
    func applyLog() { applyUnary(secondFunctions ? "10ˣ" : "LOG", secondFunctions ? pow10Fn : log10Fn) }
    func applySqrt() { applyUnary(secondFunctions ? "³√" : "√", secondFunctions ? cbrtFn : sqrtFn) }
    func applySquare() { applyUnary(secondFunctions ? "x³" : "x²", secondFunctions ? cubeFn : squareFn) }
    func applyReciprocal() { applyUnary(secondFunctions ? "n!" : "1/x", secondFunctions ? factorialFn : reciprocalFn) }
    func applyAbs() { applyUnary("|x|", absFn) }
    func applyRand() {
        inputConstant(Double.random(in: 0..<1), label: "RND")
    }

    func applyPower() { inputOp(secondFunctions ? .root : .power) }

    // MARK: - Clipboard

    func copyDisplay() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(display, forType: .string)
        copiedFlash = true
        flashStatus("RESULT COPIED TO BUFFER")
        copyResetTask?.cancel()
        copyResetTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !Task.isCancelled else { return }
            copiedFlash = false
        }
    }

    func pasteNumber() {
        guard let raw = NSPasteboard.general.string(forType: .string) else { return }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: "")
        guard let value = Double(trimmed), value.isFinite else {
            flashStatus("PASTE REJECTED")
            return
        }
        if isError { allClear() }
        currentValue = value
        display = DisplayFormat.string(from: value)
        entering = true
        displayIsResult = true
        flashStatus("PASTED")
    }

    // MARK: - Keyboard

    func handleKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.command) { return false }

        if let chars = event.charactersIgnoringModifiers {
            switch chars {
            case "0", "1", "2", "3", "4", "5", "6", "7", "8", "9":
                inputDigit(chars)
                return true
            case ".":
                inputDigit(".")
                return true
            case "+":
                inputOp(.add)
                return true
            case "-":
                inputOp(.subtract)
                return true
            case "*", "x", "X":
                inputOp(.multiply)
                return true
            case "/", "÷":
                inputOp(.divide)
                return true
            case "^":
                inputOp(.power)
                return true
            case "=", "\r", "\n":
                equals()
                return true
            case "%":
                percent()
                return true
            case "p", "P":
                inputPi()
                return true
            default:
                break
            }
        }

        switch event.keyCode {
        case 53: // escape
            allClear()
            return true
        case 51: // delete
            backspace()
            return true
        case 36, 76: // return / keypad enter
            equals()
            return true
        case 67: // keypad *
            inputOp(.multiply)
            return true
        case 75: // keypad /
            inputOp(.divide)
            return true
        case 69: // keypad +
            inputOp(.add)
            return true
        case 78: // keypad -
            inputOp(.subtract)
            return true
        case 65: // keypad .
            inputDigit(".")
            return true
        default:
            return false
        }
    }

    // MARK: - Internals

    private func inputConstant(_ value: Double, label: String) {
        if isError { allClear() }
        currentValue = value
        display = DisplayFormat.string(from: value)
        entering = true
        displayIsResult = true
        flashStatus(label)
    }

    private func applyUnary(_ name: String, _ fn: (Double) -> Result<Double, CalcError>) {
        if isError { return }
        switch fn(currentValue) {
        case .success(let result):
            commit(result, expression: "\(name)(\(DisplayFormat.string(from: currentValue)))")
            entering = true
            displayIsResult = true
            secondFunctions = false
            flashStatus(name)
        case .failure(let error):
            raise(error)
        }
    }

    private func commit(_ result: Double, expression: String) {
        currentValue = result
        display = DisplayFormat.string(from: result)
        let item = HistoryItem(expression: expression, result: display, value: result)
        history.insert(item, at: 0)
        if history.count > 40 {
            history = Array(history.prefix(40))
        }
    }

    private func applyBinary(_ op: BinaryOp, _ lhs: Double, _ rhs: Double) -> Result<Double, CalcError> {
        let raw: Double
        switch op {
        case .add:
            raw = lhs + rhs
        case .subtract:
            raw = lhs - rhs
        case .multiply:
            raw = lhs * rhs
        case .divide:
            guard rhs != 0 else { return .failure(.divideByZero) }
            raw = lhs / rhs
        case .power:
            raw = pow(lhs, rhs)
        case .root:
            guard rhs != 0 else { return .failure(.divideByZero) }
            if lhs < 0, abs(rhs.rounded() - rhs) < 1e-12, Int(rhs.rounded()) % 2 == 0 {
                return .failure(.domain)
            }
            raw = pow(lhs, 1.0 / rhs)
        }
        guard raw.isFinite else { return .failure(.overflow) }
        return .success(raw)
    }

    private func raise(_ error: CalcError) {
        isError = true
        errorKind = error
        display = "ERROR"
        expression = error.message
        storedValue = nil
        pendingOp = nil
        lastBinary = nil
        entering = true
        status = error.status
    }

    private func refreshExpression() {
        if let op = pendingOp, let left = storedValue {
            let right = entering ? "" : DisplayFormat.string(from: currentValue)
            expression = "\(DisplayFormat.string(from: left)) \(op.symbol) \(right)".trimmingCharacters(in: .whitespaces)
        } else {
            expression = ""
        }
    }

    private func flashStatus(_ text: String) {
        status = text
        statusResetTask?.cancel()
        statusResetTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            guard !Task.isCancelled else { return }
            if !isError {
                status = hasMemory ? "OPS READY  ·  MEM \(DisplayFormat.string(from: memory))" : "OPS READY"
            }
        }
    }

    func tickClock(at now: Date) {
        stardateText = Stardate.tngDigits(from: now)
        earthTimeText = Stardate.earthTime(from: now)
    }

    // MARK: - Function implementations

    private func toRadians(_ value: Double) -> Double {
        angleMode == .degrees ? value * .pi / 180.0 : value
    }

    private func fromRadians(_ value: Double) -> Double {
        angleMode == .degrees ? value * 180.0 / .pi : value
    }

    private func sinFn(_ x: Double) -> Result<Double, CalcError> {
        finite(sin(toRadians(x)))
    }

    private func cosFn(_ x: Double) -> Result<Double, CalcError> {
        finite(cos(toRadians(x)))
    }

    private func tanFn(_ x: Double) -> Result<Double, CalcError> {
        let radians = toRadians(x)
        let cosine = cos(radians)
        if abs(cosine) < 1e-15 { return .failure(.domain) }
        return finite(tan(radians))
    }

    private func asinFn(_ x: Double) -> Result<Double, CalcError> {
        guard x >= -1, x <= 1 else { return .failure(.domain) }
        return finite(fromRadians(asin(x)))
    }

    private func acosFn(_ x: Double) -> Result<Double, CalcError> {
        guard x >= -1, x <= 1 else { return .failure(.domain) }
        return finite(fromRadians(acos(x)))
    }

    private func atanFn(_ x: Double) -> Result<Double, CalcError> {
        finite(fromRadians(atan(x)))
    }

    private func lnFn(_ x: Double) -> Result<Double, CalcError> {
        guard x > 0 else { return .failure(.domain) }
        return finite(log(x))
    }

    private func log10Fn(_ x: Double) -> Result<Double, CalcError> {
        guard x > 0 else { return .failure(.domain) }
        return finite(log10(x))
    }

    private func expFn(_ x: Double) -> Result<Double, CalcError> {
        finite(exp(x))
    }

    private func pow10Fn(_ x: Double) -> Result<Double, CalcError> {
        finite(pow(10.0, x))
    }

    private func sqrtFn(_ x: Double) -> Result<Double, CalcError> {
        guard x >= 0 else { return .failure(.domain) }
        return finite(sqrt(x))
    }

    private func cbrtFn(_ x: Double) -> Result<Double, CalcError> {
        finite(cbrt(x))
    }

    private func squareFn(_ x: Double) -> Result<Double, CalcError> {
        finite(x * x)
    }

    private func cubeFn(_ x: Double) -> Result<Double, CalcError> {
        finite(x * x * x)
    }

    private func reciprocalFn(_ x: Double) -> Result<Double, CalcError> {
        guard x != 0 else { return .failure(.divideByZero) }
        return finite(1.0 / x)
    }

    private func absFn(_ x: Double) -> Result<Double, CalcError> {
        .success(abs(x))
    }

    private func factorialFn(_ x: Double) -> Result<Double, CalcError> {
        guard x >= 0, abs(x - x.rounded()) < 1e-10 else { return .failure(.domain) }
        let n = Int(x.rounded())
        guard n <= 170 else { return .failure(.overflow) }
        var result = 1.0
        if n > 1 {
            for i in 2...n { result *= Double(i) }
        }
        return finite(result)
    }

    private func finite(_ value: Double) -> Result<Double, CalcError> {
        value.isFinite ? .success(value) : .failure(.overflow)
    }
}

enum DisplayFormat {
    static func string(from value: Double) -> String {
        if value == 0 { return "0" }
        guard value.isFinite else { return "∞" }

        let absVal = abs(value)
        if absVal >= 1e12 || (absVal > 0 && absVal < 1e-9) {
            let formatter = NumberFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.numberStyle = .scientific
            formatter.exponentSymbol = "e"
            formatter.maximumFractionDigits = 8
            formatter.usesGroupingSeparator = false
            return formatter.string(from: NSNumber(value: value)) ?? String(value)
        }

        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 12
        formatter.minimumFractionDigits = 0
        formatter.usesGroupingSeparator = false
        formatter.decimalSeparator = "."
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }
}
