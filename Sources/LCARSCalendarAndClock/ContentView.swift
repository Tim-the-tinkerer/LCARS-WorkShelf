import LCARSChronometry
import SwiftUI
import LCARSControls

struct ContentView: View {
    @StateObject private var model = AppModel()
    @State private var metrics = LCARSMetrics(size: CGSize(width: 920, height: 640))

    var body: some View {
        GeometryReader { geo in
            let proposed = LCARSMetrics(size: geo.size)
            HStack(spacing: 0) {
                sidebar
                    .frame(width: metrics.sidebarWidth)

                VStack(spacing: 0) {
                    headerBar
                        .frame(height: metrics.headerHeight)

                    mainContent
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    footerBar
                        .frame(height: metrics.footerHeight)
                }
                .padding(.trailing, metrics.scaled(10))
                .padding(.bottom, metrics.scaled(8))
            }
            .background(LCARS.black)
            .onLiveClockTick { model.tickLive(at: $0) }
            .environment(\.lcarsMetrics, metrics)
            .environment(\.lcarsControlMetrics, LCARSControlMetrics(
                scale: metrics.scale, railLabelMinimumScale: 0.55, captionColor: LCARS.dim,
                outlinedSegments: true
            ))
            .onAppear { metrics = proposed }
            .onChange(of: geo.size) { newSize in
                let next = LCARSMetrics(size: newSize)
                if next.exceedsResizeThreshold(from: metrics, dimensionTolerance: 20) {
                    metrics = next
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .calendarAndClockCopy)) { _ in
                model.copyCurrentStardate()
            }
            .onReceive(NotificationCenter.default.publisher(for: .calendarAndClockToggleMode)) { _ in
                let next: StardateMode = model.mode == .tng ? .modern : .tng
                model.setMode(next)
            }
            .onReceive(NotificationCenter.default.publisher(for: .calendarAndClockToggleUTC)) { _ in
                model.setUseUTC(!model.useUTC)
            }
            .onReceive(NotificationCenter.default.publisher(for: .calendarAndClockToday)) { _ in
                model.setPane(.calendar)
                model.goToToday()
            }
            .onReceive(NotificationCenter.default.publisher(for: .calendarAndClockPrevMonth)) { _ in
                model.setPane(.calendar)
                model.shiftMonth(by: -1)
            }
            .onReceive(NotificationCenter.default.publisher(for: .calendarAndClockNextMonth)) { _ in
                model.setPane(.calendar)
                model.shiftMonth(by: 1)
            }
            .onReceive(NotificationCenter.default.publisher(for: .calendarAndClockShowCalendar)) { _ in
                model.setPane(.calendar)
            }
            .onReceive(NotificationCenter.default.publisher(for: .calendarAndClockShowClock)) { _ in
                model.setPane(.clock)
            }
        }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: metrics.scaled(6)) {
            LCARSRailHeading(color: LCARSColors.orange, elbowRadius: metrics.elbowRadius, tracking: 1.6, bottomPadding: 10)

            VStack(alignment: .leading, spacing: metrics.scaled(10)) {
                LCARSSegmentControl(
                    label: "DISPLAY",
                    options: AppPane.allCases.map(\.rawValue),
                    selection: model.pane.rawValue,
                    activeColor: LCARSColors.orange,
                    inactiveColor: LCARSColors.peach
                ) { label in
                    if let pane = AppPane(rawValue: label) {
                        model.setPane(pane)
                    }
                }

                LCARSStardateModeControl(label: "STARDATE MODE", mode: model.mode) {
                    model.setMode($0)
                }

                LCARSChronometerControl(label: "STARDATE CLOCK", useUTC: model.useUTC) {
                    model.setUseUTC($0)
                }

                if model.pane == .calendar {
                    LCARSSegmentControl(
                        label: "WEEK START",
                        options: ["SUN", "MON"],
                        selection: model.weekStartsMonday ? "MON" : "SUN",
                        activeColor: LCARSColors.salmon,
                        inactiveColor: LCARSColors.purple
                    ) { label in
                        model.setWeekStartsMonday(label == "MON")
                    }

                    Button("TODAY") {
                        model.goToToday()
                    }
                    .buttonStyle(LCARSButtonStyle(color: LCARSColors.amber, compact: true))
                    .help("Jump to today (⌘T)")
                }

                Button("COPY") {
                    model.copyCurrentStardate()
                }
                .buttonStyle(LCARSButtonStyle(color: model.pane == .calendar ? LCARSColors.peach : LCARSColors.amber, compact: true))
                .help(model.pane == .calendar ? "Copy selected stardate (⌘C)" : "Copy stardate to clipboard (⌘C)")

                Spacer(minLength: 0)

                metaBlock
            }
            .padding(.horizontal, metrics.scaled(8))
            .padding(.bottom, metrics.scaled(10))
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(LCARS.panel)
    }

    private var metaBlock: some View {
        VStack(alignment: .leading, spacing: metrics.scaled(4)) {
            Text(model.pane == .calendar ? "SELECTED" : "TELEMETRY")
                .font(metrics.font(6.5, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(LCARS.dim)

            HStack {
                Text("DAY")
                    .font(metrics.font(7, weight: .bold))
                    .foregroundStyle(LCARS.dim)
                Spacer()
                Text(String(format: "%03d", model.pane == .calendar ? model.selectedDayOfYear : model.liveDayOfYear))
                    .font(metrics.monoFont(9, weight: .semibold))
                    .foregroundStyle(LCARSColors.cyan)
            }

            HStack {
                Text("TNG")
                    .font(metrics.font(7, weight: .bold))
                    .foregroundStyle(LCARS.dim)
                Spacer()
                Text(String(format: "%.1f", model.pane == .calendar ? model.selectedTNGValue : model.liveTNGValue))
                    .font(metrics.monoFont(8, weight: .semibold))
                    .foregroundStyle(LCARSColors.amber)
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
            }

            Text(model.mode.formulaDescription)
                .font(metrics.font(6, weight: .medium))
                .foregroundStyle(LCARS.dim.opacity(0.85))
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(metrics.scaled(8))
        .background(
            RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
                .fill(Color.white.opacity(0.04))
        )
    }

    // MARK: - Header / footer

    private var headerBar: some View {
        HStack(spacing: metrics.scaled(8)) {
            Capsule()
                .fill(LCARSColors.amber)
                .frame(height: metrics.scaled(14))

            Text(model.pane.headerTitle)
                .font(metrics.font(11, weight: .bold))
                .tracking(1.4)
                .foregroundStyle(.black)
                .padding(.horizontal, metrics.scaled(12))
                .padding(.vertical, metrics.scaled(5))
                .background(LCARSColors.peach, in: Capsule())

            Spacer(minLength: 0)

            Text(model.useUTC ? "UTC" : "LOCAL")
                .font(metrics.font(9, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(.black)
                .padding(.horizontal, metrics.scaled(10))
                .padding(.vertical, metrics.scaled(4))
                .background(LCARSColors.cyan, in: Capsule())

            Text(model.mode.rawValue)
                .font(metrics.font(9, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(.black)
                .padding(.horizontal, metrics.scaled(10))
                .padding(.vertical, metrics.scaled(4))
                .background(LCARSColors.blue, in: Capsule())
        }
        .padding(.top, metrics.scaled(6))
    }

    private var footerBar: some View {
        HStack(spacing: metrics.scaled(8)) {
            Capsule()
                .fill(LCARSColors.salmon)
                .frame(width: metrics.scaled(48), height: metrics.scaled(12))

            Text(model.copiedFlash ? "STARDATE COPIED TO BUFFER" : footerIdleLabel)
                .font(metrics.font(7.5, weight: .bold))
                .tracking(0.7)
                .foregroundStyle(model.copiedFlash ? LCARSColors.amber : LCARS.dim)

            Spacer(minLength: 0)

            Button {
                model.copyLiveStardate()
            } label: {
                Text(Stardate.digits(from: model.liveStardateText))
                    .font(metrics.monoFont(11, weight: .bold))
                    .foregroundStyle(LCARSColors.amber)
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
            }
            .buttonStyle(.plain)
            .help("Click to copy live stardate")

            Text(model.liveEarthTimeText)
                .font(metrics.monoFont(9, weight: .semibold))
                .foregroundStyle(LCARSColors.lavender)
                .lineLimit(1)
                .minimumScaleFactor(0.6)

            Capsule()
                .fill(LCARSColors.purple)
                .frame(width: metrics.scaled(36), height: metrics.scaled(12))
        }
        .padding(.top, metrics.scaled(4))
    }

    private var footerIdleLabel: String {
        model.pane == .calendar ? "LIVE CHRONOMETER" : "EARTH REFERENCE"
    }

    // MARK: - Main content

    @ViewBuilder
    private var mainContent: some View {
        switch model.pane {
        case .calendar:
            CalendarView(model: model)
        case .clock:
            ClockView(model: model)
        }
    }
}

// MARK: - App notifications

extension Notification.Name {
    static let calendarAndClockCopy = Notification.Name("calendarAndClock.copy")
    static let calendarAndClockToggleMode = Notification.Name("calendarAndClock.toggleMode")
    static let calendarAndClockToggleUTC = Notification.Name("calendarAndClock.toggleUTC")
    static let calendarAndClockToday = Notification.Name("calendarAndClock.today")
    static let calendarAndClockPrevMonth = Notification.Name("calendarAndClock.prevMonth")
    static let calendarAndClockNextMonth = Notification.Name("calendarAndClock.nextMonth")
    static let calendarAndClockShowCalendar = Notification.Name("calendarAndClock.showCalendar")
    static let calendarAndClockShowClock = Notification.Name("calendarAndClock.showClock")
}
