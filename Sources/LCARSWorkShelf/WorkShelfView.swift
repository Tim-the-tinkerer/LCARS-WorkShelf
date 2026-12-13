import LCARSChronometry
import AppKit
import Combine
import SwiftUI
import LCARSControls
import LCARSFileManager
import LCARSStationSupport

enum LCARS {
    static let dim = Color(red: 0.55, green: 0.36, blue: 0.20)
    static let panel = Color(red: 0.035, green: 0.04, blue: 0.055)
}

extension StationID {

    var tileTitle: String {
        switch self {
        case .workShelf: "WORKSHELF"
        case .fileManager: "FILE MANAGER"
        case .notebook: "NOTEBOOK"
        case .terminal: "TERMINAL"
        case .calendar: "CHRONOMETER"
        case .calculator: "CALCULATOR"
        case .mail: "MAIL"
        }
    }

    var subtitle: String {
        switch self {
        case .workShelf: "STATIONS / LOCATIONS"
        case .fileManager: "FILES / VOLUMES / MEDIA"
        case .notebook: "LOGS / RECORDS / COMMS"
        case .terminal: "SHELL / PROFILES / SESSIONS"
        case .calendar: "CALENDAR / CLOCK / STARDATE"
        case .calculator: "COMPUTATION / SCIENCE / LOG"
        case .mail: "INBOX / TRANSMIT / STATIONS"
        }
    }

    var color: Color {
        switch self {
        case .workShelf: LCARSColors.orange
        case .fileManager: LCARSColors.orange
        case .notebook: LCARSColors.peach
        case .terminal: LCARSColors.lavender
        case .calendar: LCARSColors.blue
        case .calculator: LCARSColors.magenta
        case .mail: LCARSColors.cyan
        }
    }
}

@MainActor
struct WorkShelfView: View {
    let fileManager: FileManagerStationSession
    @Environment(\.openWindow) private var openWindow
    @State private var now = Date()
    @State private var recents = FileManagerStationSession.recentFolders()
    @State private var calculator = ShelfCalculator()
    @State private var showCalculator = false

    var body: some View {
        GeometryReader { proxy in
            let compact = proxy.size.width < 940
            HStack(spacing: 0) {
                rail(compact: compact)
                    .frame(width: compact ? 150 : 184)
                VStack(spacing: 12) {
                    header
                    ScrollView {
                        VStack(spacing: 14) {
                            appGrid(compact: compact)
                            HStack(alignment: .top, spacing: 14) {
                                locationPanel
                                if showCalculator { calculatorPanel }
                                else { chronometerPanel }
                            }
                        }
                    }
                    footer
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 10)
            }
            .background(Color.black)
        }
        .frame(minWidth: 760, minHeight: 560)
        .onLiveClockTick { now = $0 }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            recents = FileManagerStationSession.recentFolders()
        }
    }

    private func rail(compact: Bool) -> some View {
        VStack(spacing: 7) {
            ZStack(alignment: .bottomTrailing) {
                WorkShelfElbow(radius: 54)
                    .fill(LCARSColors.orange)
                Text("WORK\nSHELF")
                    .font(.system(size: compact ? 20 : 25, weight: .black, design: .rounded))
                    .foregroundStyle(.black).multilineTextAlignment(.trailing)
                    .padding(14)
            }.frame(height: 142)

            ForEach(StationID.tools) { app in
                Button { openWindow(id: app.rawValue) } label: {
                    HStack {
                        Circle().fill(Color.black).frame(width: 7, height: 7)
                        Text(app.tileTitle).frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }.buttonStyle(RailButton(color: app.color))
            }
            Spacer()
            Button("CALC PANEL") { showCalculator.toggle() }.buttonStyle(RailButton(color: LCARSColors.cyan))
            Button("REFRESH") { recents = FileManagerStationSession.recentFolders() }.buttonStyle(RailButton(color: LCARSColors.amber))
            Rectangle().fill(LCARSColors.purple).frame(height: 46)
            Rectangle().fill(LCARSColors.blue).frame(height: 20)
        }
        .padding(.leading, 10).padding(.bottom, 10)
        .background(Color.black)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("LCARS WORKSHELF")
                .font(.system(size: 24, weight: .black, design: .rounded)).foregroundStyle(LCARSColors.peach)
            Rectangle().fill(LCARSColors.orange).frame(height: 10)
            Text(earthTime).font(.system(size: 14, weight: .bold, design: .monospaced)).foregroundStyle(LCARSColors.amber)
            Capsule().fill(LCARSColors.purple).frame(width: 52, height: 20).overlay(Text("001").font(.caption.bold()).foregroundStyle(.black))
        }.padding(.top, 12)
    }

    private func appGrid(compact: Bool) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: compact ? 2 : 3), spacing: 10) {
            ForEach(StationID.tools) { app in
                Button { openWindow(id: app.rawValue) } label: {
                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 14).fill(app.color).frame(width: 16)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(app.tileTitle).font(.system(size: 16, weight: .black, design: .rounded)).foregroundStyle(app.color)
                            Text(app.subtitle).font(.system(size: 9, weight: .bold, design: .rounded)).foregroundStyle(LCARSColors.peach.opacity(0.72))
                        }
                        Spacer()
                        Text("OPEN").font(.system(size: 10, weight: .black, design: .rounded)).foregroundStyle(.black)
                            .padding(.horizontal, 12).padding(.vertical, 6).background(app.color).clipShape(Capsule())
                    }.padding(12).frame(maxWidth: .infinity, minHeight: 92).background(LCARS.panel).clipShape(RoundedRectangle(cornerRadius: 18))
                }.buttonStyle(.plain)
            }
        }
    }

    private var locationPanel: some View {
        panel(title: "LOCATION ACCESS", color: LCARSColors.orange) {
            HStack(spacing: 7) {
                locationButton("HOME", FileManager.default.homeDirectoryForCurrentUser, LCARSColors.orange)
                locationButton("DOCS", FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0], LCARSColors.amber)
                locationButton("DESKTOP", FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0], LCARSColors.peach)
                locationButton("DOWNLOADS", FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0], LCARSColors.salmon)
            }
            Divider().overlay(LCARS.dim)
            Text("RECENT SECTORS").font(.system(size: 10, weight: .bold, design: .rounded)).foregroundStyle(LCARS.dim)
            if recents.isEmpty {
                Text("NO FILE MANAGER ACTIVITY ACQUIRED")
                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(LCARSColors.peach.opacity(0.55)).padding(.vertical, 18)
            } else {
                ForEach(recents) { item in
                    Button { openLocation(item.url) } label: {
                        HStack {
                            Text(item.label).font(.system(size: 12, weight: .bold, design: .rounded)).foregroundStyle(LCARSColors.peach)
                            Spacer()
                            Text(item.path).lineLimit(1).truncationMode(.middle).font(.system(size: 10, design: .monospaced)).foregroundStyle(LCARSColors.cyan.opacity(0.7))
                        }.padding(.vertical, 5)
                    }.buttonStyle(.plain)
                }
            }
        }
    }

    private var chronometerPanel: some View {
        panel(title: "TEMPORAL ARRAY", color: LCARSColors.blue) {
            Text(earthDate.uppercased()).font(.system(size: 13, weight: .bold, design: .rounded)).foregroundStyle(LCARSColors.peach)
            Text(earthTime).font(.system(size: 38, weight: .medium, design: .monospaced)).foregroundStyle(LCARSColors.amber).minimumScaleFactor(0.6)
            dataLine("TNG", tngStardate)
            dataLine("MODERN", modernStardate)
            Spacer(minLength: 6)
            Button("OPEN CHRONOMETER") { openWindow(id: StationID.calendar.rawValue) }.buttonStyle(PillButton(color: LCARSColors.blue))
        }.frame(maxWidth: 390)
    }

    private var calculatorPanel: some View {
        panel(title: "COMPUTATION ARRAY", color: LCARSColors.magenta) {
            Text(calculator.display).font(.system(size: 30, weight: .medium, design: .monospaced)).foregroundStyle(LCARSColors.amber)
                .frame(maxWidth: .infinity, alignment: .trailing).lineLimit(1).minimumScaleFactor(0.5)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 4), spacing: 5) {
                ForEach(["7","8","9","÷","4","5","6","×","1","2","3","−","0",".","=","+"] , id: \.self) { key in
                    Button(key) { calculator.press(key) }.buttonStyle(PillButton(color: "+−×÷=".contains(key) ? LCARSColors.orange : LCARSColors.peach))
                }
            }
            HStack { Button("CLEAR") { calculator.clear() }.buttonStyle(PillButton(color: LCARSColors.salmon)); Button("FULL") { openWindow(id: StationID.calculator.rawValue) }.buttonStyle(PillButton(color: LCARSColors.magenta)) }
        }.frame(maxWidth: 390)
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Capsule().fill(LCARSColors.salmon).frame(width: 120, height: 14)
            Rectangle().fill(LCARSColors.orange).frame(height: 8)
            Text("SUITE \(StationID.tools.count) STATIONS  •  \(hostName.uppercased())  •  NOMINAL")
                .font(.system(size: 9, weight: .bold, design: .monospaced)).foregroundStyle(LCARSColors.peach.opacity(0.7))
        }
    }

    private func panel<Content: View>(title: String, color: Color, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack { Text(title).font(.system(size: 14, weight: .black, design: .rounded)).foregroundStyle(.black); Spacer() }
                .padding(.horizontal, 12).padding(.vertical, 7).background(color).clipShape(Capsule())
            content()
        }.padding(12).frame(maxWidth: .infinity, minHeight: 250, alignment: .top).background(LCARS.panel).clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private func openLocation(_ url: URL) {
        fileManager.openLocation(url)
        openWindow(id: StationID.fileManager.rawValue)
    }

    private func locationButton(_ title: String, _ url: URL, _ color: Color) -> some View {
        Button(title) { openLocation(url) }.buttonStyle(PillButton(color: color))
    }

    private func dataLine(_ label: String, _ value: String) -> some View {
        HStack { Text(label).foregroundStyle(LCARS.dim); Spacer(); Text(value).foregroundStyle(LCARSColors.cyan) }
            .font(.system(size: 11, weight: .bold, design: .monospaced))
    }

    private var earthDate: String { now.formatted(date: .long, time: .omitted) }
    private var earthTime: String { now.formatted(date: .omitted, time: .standard) }
    private var modernStardate: String { Stardate.modernDigits(from: now, calendar: .current) }
    private var tngStardate: String { Stardate.wallClockTNGDigits(from: now, calendar: .current) }
    private var hostName: String { Host.current().localizedName ?? "MACINTOSH" }
}

struct RailButton: ButtonStyle {
    let color: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 10, weight: .black, design: .rounded)).foregroundStyle(.black)
            .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 29)
            .background(color.opacity(configuration.isPressed ? 0.75 : 1)).clipShape(Capsule())
    }
}

struct WorkShelfElbow: Shape {
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: radius, y: 0))
        path.addLine(to: CGPoint(x: rect.maxX, y: 0))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: 0, y: rect.maxY))
        path.addLine(to: CGPoint(x: 0, y: radius))
        path.addQuadCurve(to: CGPoint(x: radius, y: 0), control: .zero)
        path.closeSubpath()
        return path
    }
}

struct PillButton: ButtonStyle {
    let color: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 10, weight: .black, design: .rounded)).foregroundStyle(.black)
            .frame(maxWidth: .infinity).padding(.vertical, 6).padding(.horizontal, 8)
            .background(color.opacity(configuration.isPressed ? 0.75 : 1)).clipShape(Capsule())
    }
}

struct ShelfCalculator {
    var display = "0"
    private var accumulator: Double?
    private var operation: String?
    private var entering = false

    mutating func press(_ key: String) {
        if key == "=" { evaluate(); return }
        if ["+", "−", "×", "÷"].contains(key) {
            if operation != nil { evaluate() }
            accumulator = Double(display) ?? 0; operation = key; entering = false; return
        }
        if key == "." && display.contains(".") && entering { return }
        display = entering ? display + key : (key == "." ? "0." : key)
        entering = true
    }

    mutating func evaluate() {
        guard let lhs = accumulator, let op = operation, let rhs = Double(display) else { return }
        let value: Double
        switch op { case "+": value = lhs + rhs; case "−": value = lhs - rhs; case "×": value = lhs * rhs; default: value = rhs == 0 ? .nan : lhs / rhs }
        display = value.isFinite ? format(value) : "ERROR"
        accumulator = nil; operation = nil; entering = false
    }

    mutating func clear() { display = "0"; accumulator = nil; operation = nil; entering = false }
    private func format(_ value: Double) -> String { value.rounded() == value ? String(format: "%.0f", value) : String(format: "%.8g", value) }
}
