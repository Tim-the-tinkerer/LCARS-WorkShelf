import LCARSControls
import AppKit
import SwiftUI
import LCARSChronometry

struct ContentView: View {
    @StateObject private var settings: TerminalSettings
    @StateObject private var profiles: ProfileStore
    @StateObject private var model: TerminalSessionModel
    @StateObject private var bridge = TerminalCommandBridge()
    @State private var metrics = LCARSMetrics(size: CGSize(width: 1100, height: 720))

    init() {
        let settings = TerminalSettings()
        let profiles = ProfileStore()
        _settings = StateObject(wrappedValue: settings)
        _profiles = StateObject(wrappedValue: profiles)
        _model = StateObject(wrappedValue: TerminalSessionModel(settings: settings, profiles: profiles))
    }

    var body: some View {
        GeometryReader { geo in
            let proposed = LCARSMetrics(size: geo.size)
            VStack(spacing: 0) {
                // Keep chrome clear of traffic lights under fullSizeContentView.
                Color.clear.frame(height: max(geo.safeAreaInsets.top, 28))

                LCARSHeaderBar()
                    .environment(\.lcarsMetrics, metrics)

                HStack(spacing: 0) {
                    LCARSSidebar()
                        .environment(\.lcarsMetrics, metrics)

                    VStack(spacing: 0) {
                        HStack(spacing: 0) {
                            Rectangle()
                                .fill(model.alertMode.headerBadgeColor)
                                .frame(width: metrics.scaled(14), height: metrics.scaled(12))
                            Capsule()
                                .fill(model.alertMode.pathBarColor)
                                .frame(height: metrics.scaled(10))
                                .padding(.trailing, metrics.scaled(8))
                        }
                        .frame(height: metrics.scaled(14))

                        LCARSTabBar()
                            .environment(\.lcarsMetrics, metrics)

                        terminalStack
                            .padding(.trailing, metrics.scaled(8))
                            .padding(.bottom, metrics.scaled(4))

                        LCARSFooterBar()
                            .environment(\.lcarsMetrics, metrics)
                            .padding(.trailing, metrics.scaled(4))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(LCARS.black)
            .onLiveClockTick { model.refreshChronometers(at: $0) }
            .environment(\.lcarsMetrics, metrics)
            .environment(\.lcarsPalette, LCARSPalette.forAlert(model.alertMode))
            .environmentObject(model)
            .environmentObject(settings)
            .environmentObject(profiles)
            .environmentObject(bridge)
            .onAppear {
                metrics = proposed
            }
            .onChange(of: geo.size) { newSize in
                let next = LCARSMetrics(size: newSize)
                if next.exceedsResizeThreshold(from: metrics, dimensionTolerance: 40) {
                    metrics = next
                }
            }
            .overlay {
                Rectangle()
                    .fill(model.alertMode.chromeTint)
                    .allowsHitTesting(false)
            }
            .preferredColorScheme(.dark)
        }
        .frame(minWidth: 720, minHeight: 480)
        .ignoresSafeArea(.container, edges: .top)
        .sheet(isPresented: $model.showSettings) {
            LCARSSettingsView()
                .environmentObject(model)
                .environmentObject(settings)
                .environmentObject(profiles)
        }
        .sheet(isPresented: $model.showProfiles) {
            LCARSProfilesView()
                .environmentObject(model)
                .environmentObject(settings)
                .environmentObject(profiles)
        }
    }

    private var terminalStack: some View {
        ZStack {
            LCARS.panel

            ForEach(model.tabs) { tab in
                TerminalHostContainer(
                    tab: tab,
                    isActive: tab.id == model.activeTabID,
                    allowFocus: tab.id == model.activeTabID && !model.isPresentingSheet,
                    bridge: bridge,
                    onProcessExited: { id in
                        model.markTabDead(id: id)
                    },
                    onTitleChange: { id, title in
                        model.updateTabTitle(id: id, title: title)
                    },
                    onDirectoryChange: { id, path in
                        model.updateWorkingDirectory(id: id, path: path)
                    }
                )
                .opacity(tab.id == model.activeTabID ? 1 : 0)
                .allowsHitTesting(tab.id == model.activeTabID && !model.isPresentingSheet)
                .padding(metrics.scaled(6))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LCARS.panel)
        .clipShape(RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
                .stroke(model.alertMode.headerBadgeColor.opacity(0.55), lineWidth: 1.5)
        )
        .padding(.leading, metrics.scaled(2))
    }
}
