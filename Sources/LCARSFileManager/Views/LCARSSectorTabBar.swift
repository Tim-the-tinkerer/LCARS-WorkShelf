import SwiftUI
import LCARSControls

struct LCARSSectorTabBar: View {
    @EnvironmentObject private var browser: FileBrowserModel
    @EnvironmentObject private var navigation: NavigationAndSectorTabCoordinator
    @Environment(\.lcarsMetrics) private var metrics
    @Environment(\.lcarsPalette) private var palette

    var body: some View {
        HStack(spacing: metrics.scaled(4)) {
            Text("STACK")
                .font(metrics.font(8, weight: .bold))
                .tracking(1.4)
                .foregroundStyle(LCARS.dim)
                .frame(width: metrics.scaled(44), alignment: .leading)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: metrics.scaled(4)) {
                    ForEach(navigation.sectorTabs) { tab in
                        sectorTabButton(tab)
                    }

                    Button("+") {
                        browser.newSectorTab()
                    }
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.cyan))
                    .help("Open a new sector tab (⌘T)")
                    .disabled(!navigation.canAddSectorTab)
                }
                .padding(.vertical, metrics.scaled(2))
            }
        }
        .padding(.horizontal, metrics.scaled(8))
        .padding(.vertical, metrics.scaled(2))
    }

    private func sectorTabButton(_ tab: FileSectorTab) -> some View {
        let isActive = navigation.activeSectorTabID == tab.id

        return HStack(spacing: metrics.scaled(2)) {
            Button(tab.title) {
                browser.selectSectorTab(tab.id)
            }
            .buttonStyle(.plain)
            .font(metrics.font(8, weight: .bold))
            .tracking(0.6)
            .foregroundStyle(isActive ? .black : LCARSColors.peach)
            .lineLimit(1)

            if navigation.sectorTabs.count > 1 {
                Button("×") {
                    browser.closeSectorTab(tab.id)
                }
                .buttonStyle(.plain)
                .font(metrics.font(9, weight: .bold))
                .foregroundStyle(isActive ? .black.opacity(0.7) : LCARS.dim)
                .help("Close tab (⌘W)")
            }
        }
        .padding(.horizontal, metrics.scaled(8))
        .padding(.vertical, metrics.scaled(4))
        .background(isActive ? palette.primary : LCARS.panel.opacity(0.85), in: Capsule())
        .overlay(
            Capsule()
                .stroke(isActive ? palette.primary : LCARS.dim.opacity(0.4), lineWidth: 1)
        )
        .onWindowRightClick { browser.showSectorTabContextMenu(for: tab, at: $0) }
    }
}