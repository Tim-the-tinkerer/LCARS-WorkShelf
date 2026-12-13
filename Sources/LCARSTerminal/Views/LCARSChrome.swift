import LCARSChronometry
import SwiftUI
import LCARSControls

// MARK: - Header

struct LCARSHeaderBar: View {
    @EnvironmentObject private var model: TerminalSessionModel
    @EnvironmentObject private var settings: TerminalSettings
    @Environment(\.lcarsMetrics) private var metrics

    var body: some View {
        HStack(spacing: metrics.scaled(6)) {
            Text("LCARS")
                .font(metrics.font(13, weight: .bold))
                .tracking(1.5)
                .foregroundStyle(.black)
                .frame(width: metrics.sidebarWidth - metrics.scaled(8), alignment: .leading)
                .padding(.leading, metrics.scaled(16))
                .padding(.bottom, metrics.scaled(4))
                .background(
                    model.alertMode.headerBadgeColor,
                    in: UnevenRoundedRectangle(
                        topLeadingRadius: 0,
                        bottomLeadingRadius: metrics.elbowRadius,
                        bottomTrailingRadius: 0,
                        topTrailingRadius: 0
                    )
                )

            HStack(spacing: metrics.scaled(10)) {
                if !metrics.compactWidth {
                    Text(model.stardateText)
                        .font(metrics.monoFont(8.5))
                        .foregroundStyle(.black)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .fixedSize(horizontal: true, vertical: false)
                }

                Text(model.pathDisplay)
                    .font(metrics.font(11, weight: .bold))
                    .foregroundStyle(.black)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if !metrics.compactWidth {
                    Text(model.activeProfileLabel)
                        .font(metrics.font(9, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(.black.opacity(0.8))
                        .lineLimit(1)
                        .layoutPriority(1)
                        .help("Active session profile")
                }

                if !metrics.compactWidth {
                    Text(settings.shipName)
                        .font(metrics.font(9, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(.black.opacity(0.75))
                        .lineLimit(1)
                        .layoutPriority(1)
                }
            }
            .padding(.horizontal, metrics.scaled(14))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(model.alertMode.pathBarColor, in: Capsule())

            Button {
                model.cycleAlertMode()
            } label: {
                Text(model.alertMode.statusPillLabel)
                    .font(metrics.font(9, weight: .bold))
                    .tracking(0.6)
                    .foregroundStyle(.black)
                    .lineLimit(1)
                    .padding(.horizontal, metrics.scaled(12))
                    .frame(maxHeight: .infinity)
                    .background(
                        model.alertMode.statusPillColor,
                        in: Capsule()
                    )
            }
            .buttonStyle(.plain)
            .help("Cycle alert posture")
        }
        .padding(.trailing, metrics.scaled(8))
        .frame(height: metrics.headerHeight)
        .overlay {
            Rectangle()
                .fill(model.alertMode.chromeTint)
                .allowsHitTesting(false)
        }
    }
}

// MARK: - Sidebar

struct LCARSSidebar: View {
    @EnvironmentObject private var model: TerminalSessionModel
    @EnvironmentObject private var profiles: ProfileStore
    @EnvironmentObject private var bridge: TerminalCommandBridge
    @Environment(\.lcarsMetrics) private var metrics

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.scaled(4)) {
            // Elbow connector under header badge
            RoundedRectangle(cornerRadius: metrics.scaled(4), style: .continuous)
                .fill(model.alertMode.headerBadgeColor)
                .frame(height: metrics.scaled(10))
                .padding(.trailing, metrics.scaled(12))

            Button("NEW TAB") { model.newTab() }
                .buttonStyle(LCARSButtonStyle(color: LCARSColors.orange, compact: true))
                .help("New session with armed profile (⌘T)")
                .contextMenu {
                    ForEach(profiles.profiles) { profile in
                        Button(profile.displayName) {
                            model.newTab(profileID: profile.id)
                        }
                    }
                }

            ProfilePickerMenu()
                .environment(\.lcarsMetrics, metrics)

            Button("CLOSE TAB") { model.closeActiveTab() }
                .buttonStyle(LCARSButtonStyle(color: LCARSColors.salmon, compact: true))
                .help("Close session (⌘W)")

            Button("RESTART") { model.restartActiveTab() }
                .buttonStyle(LCARSButtonStyle(color: LCARSColors.amber, compact: true))
                .help("Restart shell (⌘R)")

            Button("CLEAR") { bridge.clear() }
                .buttonStyle(LCARSButtonStyle(color: LCARSColors.peach, compact: true))
                .help("Clear screen")

            sidebarSpacer(color: LCARS.dim)

            Button("FONT +") { model.increaseFontForActiveTab() }
                .buttonStyle(LCARSButtonStyle(color: LCARSColors.blue, compact: true))
                .help("Larger font (⌘+)")

            Button("FONT −") { model.decreaseFontForActiveTab() }
                .buttonStyle(LCARSButtonStyle(color: LCARSColors.cyan, compact: true))
                .help("Smaller font (⌘−)")

            Button("FONT ↺") { model.resetFontForActiveTab() }
                .buttonStyle(LCARSButtonStyle(color: LCARSColors.lavender, compact: true))
                .help("Reset font size to profile default")

            sidebarSpacer(color: LCARSColors.magenta)

            Button("NOMINAL") { model.setAlertMode(.nominal) }
                .buttonStyle(LCARSButtonStyle(
                    color: model.alertMode == .nominal ? LCARSColors.orange : LCARS.dim,
                    compact: true
                ))

            Button("YELLOW") { model.setAlertMode(.yellowAlert) }
                .buttonStyle(LCARSButtonStyle(
                    color: model.alertMode == .yellowAlert ? LCARS.alertYellow : LCARS.dim,
                    compact: true
                ))

            Button("RED") { model.setAlertMode(.redAlert) }
                .buttonStyle(LCARSButtonStyle(
                    color: model.alertMode == .redAlert ? LCARS.alertRed : LCARS.dim,
                    compact: true
                ))

            sidebarSpacer(color: LCARSColors.purple)

            Button("PROFILES") { model.showProfiles = true }
                .buttonStyle(LCARSButtonStyle(color: LCARSColors.blue, compact: true))
                .help("Manage profiles")

            Button("CONFIG") { model.showSettings = true }
                .buttonStyle(LCARSButtonStyle(color: LCARSColors.purple, compact: true))
                .help("Settings")

            Spacer(minLength: metrics.scaled(8))

            // Bottom elbow fill
            VStack(spacing: metrics.scaled(3)) {
                ForEach(Array(LCARS.sidebarColors.prefix(4).enumerated()), id: \.offset) { _, color in
                    Capsule()
                        .fill(color.opacity(0.85))
                        .frame(height: metrics.scaled(8))
                }
            }
            .padding(.bottom, metrics.scaled(4))
        }
        .padding(.leading, metrics.scaled(6))
        .padding(.trailing, metrics.scaled(4))
        .frame(width: metrics.sidebarWidth, alignment: .top)
    }

    private func sidebarSpacer(color: Color) -> some View {
        Capsule()
            .fill(color.opacity(0.55))
            .frame(height: metrics.scaled(6))
            .padding(.vertical, metrics.scaled(2))
    }
}

// MARK: - Tab bar

struct LCARSTabBar: View {
    @EnvironmentObject private var model: TerminalSessionModel
    @EnvironmentObject private var profiles: ProfileStore
    @Environment(\.lcarsMetrics) private var metrics

    var body: some View {
        HStack(spacing: metrics.scaled(4)) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: metrics.scaled(4)) {
                    ForEach(Array(model.tabs.enumerated()), id: \.element.id) { index, tab in
                        tabButton(tab: tab, index: index)
                    }
                }
            }

            Menu {
                ForEach(profiles.profiles) { profile in
                    Button(profile.displayName) {
                        model.newTab(profileID: profile.id)
                    }
                }
            } label: {
                Text("+")
                    .font(metrics.font(12, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(width: metrics.scaled(28), height: metrics.scaled(22))
                    .background(LCARSColors.cyan, in: Capsule())
            }
            .menuStyle(.borderlessButton)
            .help("New tab (click for profile menu)")
        }
        .padding(.horizontal, metrics.scaled(8))
        .padding(.vertical, metrics.scaled(4))
        .frame(height: metrics.tabBarHeight)
        .background(LCARS.panel)
    }

    private func tabButton(tab: TerminalTab, index: Int) -> some View {
        let isActive = tab.id == model.activeTabID
        let color: Color = {
            if !tab.isAlive { return LCARS.dim }
            if isActive { return LCARSColors.orange }
            return tab.launch.accentColor.opacity(0.75)
        }()

        return Button {
            model.selectTab(id: tab.id)
        } label: {
            HStack(spacing: metrics.scaled(4)) {
                Circle()
                    .fill(tab.isAlive ? Color.black.opacity(0.35) : LCARS.alertRed)
                    .frame(width: metrics.scaled(6), height: metrics.scaled(6))
                Text(tab.title)
                    .font(metrics.font(9, weight: .bold))
                    .tracking(0.5)
                    .foregroundStyle(.black)
                    .lineLimit(1)
            }
            .padding(.horizontal, metrics.scaled(10))
            .padding(.vertical, metrics.scaled(4))
            .background(color, in: Capsule())
            .overlay(
                Capsule()
                    .stroke(isActive ? Color.white.opacity(0.25) : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .help("\(tab.launch.profileName) — \(tab.launch.shellPath)")
        .contextMenu {
            Button("Restart Session") { model.restartTab(id: tab.id) }
            Menu("Restart With Profile") {
                ForEach(profiles.profiles) { profile in
                    Button(profile.displayName) {
                        model.restartTab(id: tab.id, withProfile: profile.id)
                    }
                }
            }
            Divider()
            Button("Close Session", role: .destructive) { model.closeTab(id: tab.id) }
        }
    }
}

// MARK: - Footer

struct LCARSFooterBar: View {
    @EnvironmentObject private var model: TerminalSessionModel
    @EnvironmentObject private var settings: TerminalSettings
    @Environment(\.lcarsMetrics) private var metrics

    var body: some View {
        HStack(spacing: metrics.scaled(8)) {
            Text("OPS")
                .font(metrics.font(9, weight: .bold))
                .tracking(1.0)
                .foregroundStyle(.black)
                .padding(.horizontal, metrics.scaled(12))
                .frame(maxHeight: .infinity)
                .background(
                    model.alertMode.footerBarColor,
                    in: UnevenRoundedRectangle(
                        topLeadingRadius: 0,
                        bottomLeadingRadius: 0,
                        bottomTrailingRadius: 0,
                        topTrailingRadius: metrics.elbowRadius * 0.45
                    )
                )

            Text(model.statusMessage)
                .font(metrics.font(10, weight: .bold))
                .tracking(0.6)
                .foregroundStyle(LCARSColors.amber)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)

            Text(model.activeProfileLabel)
                .font(metrics.monoFont(8))
                .foregroundStyle(LCARSColors.lavender)
                .lineLimit(1)

            Text("FONT \(Int(model.activeTab?.effectiveFontSize ?? settings.fontSize))")
                .font(metrics.monoFont(8))
                .foregroundStyle(LCARSColors.cyan)
                .lineLimit(1)

            Text(model.clockText)
                .font(metrics.monoFont(9))
                .foregroundStyle(LCARSColors.peach)
                .lineLimit(1)
                .padding(.trailing, metrics.scaled(8))
        }
        .frame(height: metrics.footerHeight)
        .background(LCARS.black)
        .overlay {
            Rectangle()
                .fill(model.alertMode.chromeTint)
                .allowsHitTesting(false)
        }
    }
}

// MARK: - Settings sheet

struct LCARSSettingsView: View {
    @EnvironmentObject private var model: TerminalSessionModel
    @EnvironmentObject private var settings: TerminalSettings
    @EnvironmentObject private var profiles: ProfileStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("CONFIGURATION")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .tracking(1.2)
                    .foregroundStyle(LCARSColors.orange)
                Spacer()
                Button("PROFILES") {
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        model.showProfiles = true
                    }
                }
                .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.blue))
                Button("CLOSE") { dismiss() }
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.orange))
            }

            Group {
                labeledRow("SHIP NAME") {
                    TextField("U.S.S. ENTERPRISE", text: $settings.shipName)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 280)
                }

                labeledRow("FONT SIZE") {
                    HStack {
                        Slider(value: $settings.fontSize, in: 8...28, step: 1)
                            .frame(maxWidth: 200)
                        Text("\(Int(settings.fontSize)) pt")
                            .foregroundStyle(LCARSColors.amber)
                            .frame(width: 48, alignment: .trailing)
                    }
                }

                labeledRow("STARDATE") {
                    Picker("", selection: $settings.stardateMode) {
                        ForEach(StardateMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 200)
                }

                labeledRow("UTC TIME") {
                    Toggle("", isOn: $settings.useUTC)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }

                labeledRow("DEFAULT PROFILE") {
                    Picker("", selection: Binding(
                        get: { profiles.defaultProfileID },
                        set: { profiles.setDefaultProfile(id: $0) }
                    )) {
                        ForEach(profiles.profiles) { profile in
                            Text(profile.displayName).tag(profile.id)
                        }
                    }
                    .frame(maxWidth: 220)
                }

                labeledRow("ARMED PROFILE") {
                    Picker("", selection: Binding(
                        get: {
                            if profiles.profile(id: model.selectedProfileID) != nil {
                                return model.selectedProfileID
                            }
                            return profiles.defaultProfileID
                        },
                        set: { model.selectedProfileID = $0 }
                    )) {
                        ForEach(profiles.profiles) { profile in
                            Text(profile.displayName).tag(profile.id)
                        }
                    }
                    .frame(maxWidth: 220)
                }
            }

            Text("Default font applies when a profile sets font to DEFAULT. Shell, cwd, login, env, and startup commands live on each profile.")
                .font(.system(size: 11))
                .foregroundStyle(LCARS.dim)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
        .padding(24)
        .frame(width: 520, height: 380)
        .background(LCARS.panel)
    }

    private func labeledRow<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .center) {
            Text(label)
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .tracking(0.8)
                .foregroundStyle(LCARSColors.peach)
                .frame(width: 130, alignment: .leading)
            content()
            Spacer(minLength: 0)
        }
    }
}
