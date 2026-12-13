import AppKit
import SwiftUI
import LCARSChronometry
import LCARSControls
import LCARSStationSupport

struct ContentView: View {
    @StateObject private var model = CalculatorModel()
    @State private var metrics = LCARSMetrics(size: CGSize(width: 960, height: 640))

    var body: some View {
        GeometryReader { geo in
            let proposed = LCARSMetrics(size: geo.size)
            HStack(spacing: metrics.scaled(6)) {
                sidebar
                    .frame(width: metrics.sidebarWidth)

                VStack(spacing: metrics.scaled(6)) {
                    headerBar
                        .frame(height: metrics.headerHeight)
                    displayPanel
                    keypad
                    footerBar
                        .frame(height: metrics.footerHeight)
                }

                if model.showHistory && !metrics.compact {
                    historyRail
                        .frame(width: metrics.historyWidth)
                }
            }
            .padding(.trailing, metrics.scaled(8))
            .padding(.bottom, metrics.scaled(8))
            .background(LCARS.black)
            .onLiveClockTick { model.tickClock(at: $0) }
            .environment(\.lcarsMetrics, metrics)
            .environment(\.lcarsControlMetrics, LCARSControlMetrics(
                scale: metrics.scale, railLabelMinimumScale: 0.6, captionColor: LCARS.dim,
                railInactiveOpacity: 0.38, railPressedScale: 1.0
            ))
            .background { StationKeyMonitor { model.handleKey($0) } }
            .onAppear { metrics = proposed }
            .onChange(of: geo.size) { newSize in
                let next = LCARSMetrics(size: newSize)
                if next.exceedsResizeThreshold(from: metrics, dimensionTolerance: 16) {
                    metrics = next
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .lcarsCalcCopy)) { _ in
                model.copyDisplay()
            }
            .onReceive(NotificationCenter.default.publisher(for: .lcarsCalcPaste)) { _ in
                model.pasteNumber()
            }
            .onReceive(NotificationCenter.default.publisher(for: .lcarsCalcClear)) { _ in
                model.allClear()
            }
            .onReceive(NotificationCenter.default.publisher(for: .lcarsCalcToggleScientific)) { _ in
                model.setScientific(!model.scientific)
            }
            .onReceive(NotificationCenter.default.publisher(for: .lcarsCalcToggleAngle)) { _ in
                model.setAngleMode(model.angleMode == .degrees ? .radians : .degrees)
            }
            .onReceive(NotificationCenter.default.publisher(for: .lcarsCalcToggleHistory)) { _ in
                model.setShowHistory(!model.showHistory)
            }
        }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: metrics.scaled(4)) {
            LCARSRailHeading(color: headerElbowColor, elbowRadius: metrics.elbowRadius)

            Capsule()
                .fill(headerElbowColor)
                .frame(height: metrics.scaled(8))
                .padding(.trailing, metrics.scaled(18))

            Text("MEMORY")
                .font(metrics.font(6.5, weight: .bold))
                .tracking(1.1)
                .foregroundStyle(LCARS.dim)
                .padding(.leading, metrics.scaled(4))
                .padding(.top, metrics.scaled(4))

            Button("MC") { model.memoryClear() }
                .buttonStyle(LCARSRailButtonStyle(color: LCARSColors.magenta))
                .help("Memory clear")
            Button("MR") { model.memoryRecall() }
                .buttonStyle(LCARSRailButtonStyle(color: LCARSColors.purple, active: model.hasMemory))
                .help("Memory recall")
            Button("M+") { model.memoryAdd() }
                .buttonStyle(LCARSRailButtonStyle(color: LCARSColors.lavender))
                .help("Add display to memory")
            Button("M−") { model.memorySubtract() }
                .buttonStyle(LCARSRailButtonStyle(color: LCARSColors.blue))
                .help("Subtract display from memory")

            if model.hasMemory {
                Text("MEM  \(DisplayFormat.string(from: model.memory))")
                    .font(metrics.monoFont(8, weight: .semibold))
                    .foregroundStyle(LCARSColors.cyan)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(.leading, metrics.scaled(4))
            }

            LCARSBar(color: LCARS.dim, height: 7, label: "218")

            LCARSSegmentControl(
                label: "COMPUTATION",
                options: ["BASIC", "SCI"],
                selection: model.scientific ? "SCI" : "BASIC",
                activeColor: LCARSColors.cyan,
                inactiveColor: LCARSColors.peach
            ) { label in
                model.setScientific(label == "SCI")
            }

            if model.scientific {
                LCARSSegmentControl(
                    label: "ANGLE",
                    options: AngleMode.allCases.map(\.rawValue),
                    selection: model.angleMode.rawValue,
                    activeColor: LCARSColors.amber,
                    inactiveColor: LCARSColors.salmon
                ) { label in
                    if let mode = AngleMode(rawValue: label) {
                        model.setAngleMode(mode)
                    }
                }
            }

            LCARSBar(color: LCARSColors.salmon, height: 7, label: "47")

            Button("COPY") { model.copyDisplay() }
                .buttonStyle(LCARSRailButtonStyle(color: LCARSColors.amber))
                .help("Copy result (⌘C)")

            Button(model.showHistory ? "HIDE LOG" : "SHOW LOG") {
                model.setShowHistory(!model.showHistory)
            }
            .buttonStyle(LCARSRailButtonStyle(color: LCARSColors.peach))
            .help("Toggle computation log (⌘L)")

            LCARSRailTail()
        }
        .padding(.leading, metrics.scaled(6))
        .padding(.trailing, metrics.scaled(2))
        .background(LCARS.panel)
    }

    // MARK: - Header / footer

    private var headerBar: some View {
        LCARSStationHeader(title: "COMPUTATION", elbowColor: headerElbowColor) {
            Text("STARDATE \(model.stardateText)")
                .font(metrics.monoFont(9, weight: .semibold))
                .foregroundStyle(.black)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, metrics.scaled(12))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(LCARSColors.amber, in: Capsule())

            LCARSHeaderStatus(statusLabel, color: statusColor, singleLine: true)
        }
    }

    private var footerBar: some View {
        LCARSOperationsFooter(
            status: model.copiedFlash ? "RESULT COPIED TO BUFFER" : model.status,
            statusColor: model.isError ? LCARS.alertRed : LCARSColors.amber,
            elbowRadius: metrics.elbowRadius,
            earthTime: model.earthTimeText
        ) {
            Spacer(minLength: 0)

            if model.scientific {
                Text(model.secondFunctions ? "2ND" : "1ST")
                    .font(metrics.monoFont(8, weight: .bold))
                    .foregroundStyle(model.secondFunctions ? LCARS.alertYellow : LCARSColors.lavender)
            }
        }
    }

    // MARK: - Display

    private var displayPanel: some View {
        VStack(alignment: .trailing, spacing: metrics.scaled(4)) {
            HStack {
                Text("READOUT")
                    .font(metrics.font(7, weight: .bold))
                    .tracking(1.2)
                    .foregroundStyle(LCARS.dim)
                if model.hasMemory {
                    Text("M")
                        .font(metrics.font(8, weight: .bold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, metrics.scaled(6))
                        .background(LCARSColors.magenta, in: Capsule())
                }
                Spacer()
                Text(model.expression.isEmpty ? " " : model.expression)
                    .font(metrics.monoFont(11, weight: .medium))
                    .foregroundStyle(LCARSColors.peach.opacity(0.85))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }

            Text(model.display)
                .font(metrics.monoFont(displayFontSize, weight: .bold))
                .foregroundStyle(model.isError ? LCARS.alertRed : LCARSColors.amber)
                .lineLimit(1)
                .minimumScaleFactor(0.35)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .shadow(color: (model.isError ? LCARS.alertRed : LCARSColors.amber).opacity(0.25), radius: metrics.scaled(8))
        }
        .padding(.horizontal, metrics.scaled(16))
        .padding(.vertical, metrics.scaled(12))
        .frame(maxWidth: .infinity)
        .frame(minHeight: metrics.scaled(92))
        .background(
            RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
                .fill(LCARS.display)
        )
        .overlay(
            RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
                .stroke(displayBorder.opacity(0.65), lineWidth: metrics.scaled(2))
        )
        .onTapGesture { model.copyDisplay() }
        .help("Click to copy result")
    }

    private var displayFontSize: CGFloat {
        let count = model.display.count
        if count > 16 { return 26 }
        if count > 12 { return 30 }
        return 36
    }

    private var displayBorder: Color {
        if model.isError { return LCARS.alertRed }
        return LCARSColors.orange
    }

    private var headerElbowColor: Color {
        if model.isError { return LCARS.alertRed }
        return LCARSColors.orange
    }

    private var statusLabel: String {
        if model.isError { return "RED ALERT" }
        return "NOMINAL"
    }

    private var statusColor: Color {
        if model.isError { return LCARS.alertRed }
        return LCARSColors.purple
    }

    // MARK: - Keypad

    private var keypad: some View {
        VStack(spacing: metrics.keyGap) {
            if model.scientific {
                functionRow
                extraFunctionRow
            }
            ForEach(Array(keyRows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: metrics.keyGap) {
                    ForEach(row) { key in
                        keyButton(key)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var functionRow: some View {
        HStack(spacing: metrics.keyGap) {
            keyButton(KeySpec(id: "2nd", title: "2ND", color: model.secondFunctions ? LCARS.alertYellow : LCARSColors.salmon, action: { model.toggleSecond() }))
            keyButton(KeySpec(id: "sin", title: model.secondFunctions ? "ASIN" : "SIN", color: LCARSColors.lavender, action: { model.applySin() }))
            keyButton(KeySpec(id: "cos", title: model.secondFunctions ? "ACOS" : "COS", color: LCARSColors.blue, action: { model.applyCos() }))
            keyButton(KeySpec(id: "tan", title: model.secondFunctions ? "ATAN" : "TAN", color: LCARSColors.cyan, action: { model.applyTan() }))
            keyButton(KeySpec(id: "ln", title: model.secondFunctions ? "eˣ" : "LN", color: LCARSColors.purple, action: { model.applyLn() }))
            keyButton(KeySpec(id: "log", title: model.secondFunctions ? "10ˣ" : "LOG", color: LCARSColors.magenta, action: { model.applyLog() }))
        }
    }

    private var extraFunctionRow: some View {
        HStack(spacing: metrics.keyGap) {
            keyButton(KeySpec(id: "pi", title: model.secondFunctions ? "RND" : "π", color: LCARSColors.peach, action: {
                model.secondFunctions ? model.applyRand() : model.inputPi()
            }))
            keyButton(KeySpec(id: "sqrt", title: model.secondFunctions ? "³√" : "√", color: LCARSColors.lavender, action: { model.applySqrt() }))
            keyButton(KeySpec(id: "sq", title: model.secondFunctions ? "x³" : "x²", color: LCARSColors.blue, action: { model.applySquare() }))
            keyButton(KeySpec(id: "pow", title: model.secondFunctions ? "ʸ√x" : "xʸ", color: LCARSColors.cyan, action: { model.applyPower() }))
            keyButton(KeySpec(id: "rec", title: model.secondFunctions ? "n!" : "1/x", color: LCARSColors.purple, action: { model.applyReciprocal() }))
            keyButton(KeySpec(id: "e", title: model.secondFunctions ? "|x|" : "e", color: LCARSColors.magenta, action: {
                model.secondFunctions ? model.applyAbs() : model.inputE()
            }))
        }
    }

    private var keyRows: [[KeySpec]] {
        [
            [
                KeySpec(id: "ac", title: "AC", color: LCARSColors.red, action: { model.allClear() }),
                KeySpec(id: "c", title: "C", color: LCARSColors.salmon, action: { model.clearEntry() }),
                KeySpec(id: "pct", title: "%", color: LCARSColors.amber, action: { model.percent() }),
                KeySpec(id: "div", title: "÷", color: LCARSColors.orange, emphasized: true, action: { model.inputOp(.divide) }),
            ],
            [
                KeySpec(id: "7", title: "7", color: LCARSColors.peach, emphasized: true, action: { model.inputDigit("7") }),
                KeySpec(id: "8", title: "8", color: LCARSColors.amber, emphasized: true, action: { model.inputDigit("8") }),
                KeySpec(id: "9", title: "9", color: LCARSColors.peach, emphasized: true, action: { model.inputDigit("9") }),
                KeySpec(id: "mul", title: "×", color: LCARSColors.orange, emphasized: true, action: { model.inputOp(.multiply) }),
            ],
            [
                KeySpec(id: "4", title: "4", color: LCARSColors.amber, emphasized: true, action: { model.inputDigit("4") }),
                KeySpec(id: "5", title: "5", color: LCARSColors.peach, emphasized: true, action: { model.inputDigit("5") }),
                KeySpec(id: "6", title: "6", color: LCARSColors.amber, emphasized: true, action: { model.inputDigit("6") }),
                KeySpec(id: "sub", title: "−", color: LCARSColors.orange, emphasized: true, action: { model.inputOp(.subtract) }),
            ],
            [
                KeySpec(id: "1", title: "1", color: LCARSColors.peach, emphasized: true, action: { model.inputDigit("1") }),
                KeySpec(id: "2", title: "2", color: LCARSColors.amber, emphasized: true, action: { model.inputDigit("2") }),
                KeySpec(id: "3", title: "3", color: LCARSColors.peach, emphasized: true, action: { model.inputDigit("3") }),
                KeySpec(id: "add", title: "+", color: LCARSColors.orange, emphasized: true, action: { model.inputOp(.add) }),
            ],
            [
                KeySpec(id: "pm", title: "±", color: LCARSColors.salmon, action: { model.toggleSign() }),
                KeySpec(id: "0", title: "0", color: LCARSColors.amber, emphasized: true, action: { model.inputDigit("0") }),
                KeySpec(id: "dot", title: ".", color: LCARSColors.peach, emphasized: true, action: { model.inputDigit(".") }),
                KeySpec(id: "eq", title: "=", color: LCARSColors.cyan, emphasized: true, action: { model.equals() }),
            ],
        ]
    }

    private func keyButton(_ key: KeySpec) -> some View {
        Button(action: key.action) {
            Text(key.title)
        }
        .buttonStyle(LCARSKeyStyle(color: key.color, emphasized: key.emphasized))
        .help(key.title)
    }

    // MARK: - History

    private var historyRail: some View {
        VStack(alignment: .leading, spacing: metrics.scaled(4)) {
            HStack {
                Text("LOG")
                    .font(metrics.font(9, weight: .bold))
                    .tracking(1.4)
                    .foregroundStyle(.black)
                    .padding(.horizontal, metrics.scaled(10))
                    .padding(.vertical, metrics.scaled(4))
                    .background(LCARSColors.blue, in: Capsule())
                Spacer()
                Button("PURGE") { model.clearHistory() }
                    .buttonStyle(.plain)
                    .font(metrics.font(7, weight: .bold))
                    .tracking(0.6)
                    .foregroundStyle(.black)
                    .padding(.horizontal, metrics.scaled(8))
                    .padding(.vertical, metrics.scaled(3))
                    .background(LCARSColors.salmon, in: Capsule())
                    .disabled(model.history.isEmpty)
                    .opacity(model.history.isEmpty ? 0.4 : 1)
            }

            if model.history.isEmpty {
                Text("NO ENTRIES")
                    .font(metrics.font(8, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(LCARS.dim)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(.top, metrics.scaled(8))
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: metrics.scaled(5)) {
                        ForEach(Array(model.history.enumerated()), id: \.element.id) { index, item in
                            historyRow(item, color: LCARS.railColors[index % LCARS.railColors.count])
                        }
                    }
                }
            }
        }
        .padding(.top, metrics.scaled(8))
        .padding(.trailing, metrics.scaled(2))
    }

    private func historyRow(_ item: HistoryItem, color: Color) -> some View {
        Button {
            model.recallHistory(item)
        } label: {
            VStack(alignment: .trailing, spacing: 1) {
                Text(item.expression)
                    .font(metrics.font(7, weight: .medium))
                    .foregroundStyle(.black.opacity(0.7))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                Text(item.result)
                    .font(metrics.monoFont(10, weight: .bold))
                    .foregroundStyle(.black)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(.horizontal, metrics.scaled(10))
            .padding(.vertical, metrics.scaled(5))
            .background(color, in: RoundedRectangle(cornerRadius: metrics.scaled(12), style: .continuous))
        }
        .buttonStyle(.plain)
        .help("Recall \(item.result)")
    }
}

private struct KeySpec: Identifiable {
    let id: String
    let title: String
    let color: Color
    var emphasized: Bool = false
    let action: () -> Void
}

extension Notification.Name {
    static let lcarsCalcCopy = Notification.Name("lcarsCalculator.copy")
    static let lcarsCalcPaste = Notification.Name("lcarsCalculator.paste")
    static let lcarsCalcClear = Notification.Name("lcarsCalculator.clear")
    static let lcarsCalcToggleScientific = Notification.Name("lcarsCalculator.toggleScientific")
    static let lcarsCalcToggleAngle = Notification.Name("lcarsCalculator.toggleAngle")
    static let lcarsCalcToggleHistory = Notification.Name("lcarsCalculator.toggleHistory")
}
