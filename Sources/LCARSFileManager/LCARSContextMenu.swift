import SwiftUI
import LCARSControls

struct LCARSContextMenuItem: Identifiable {
    let id = UUID()
    let label: String
    let color: Color
    let action: LCARSContextAction
    var enabled: Bool = true
    var isSectionHeader: Bool = false
}

struct LCARSContextMenuState: Identifiable {
    let id = UUID()
    let header: String
    let items: [LCARSContextMenuItem]
    /// Window coordinates from AppKit (`locationInWindow`, origin bottom-left).
    let windowLocation: CGPoint
}

struct LCARSContextMenuOverlay: View {
    @EnvironmentObject private var browser: FileBrowserModel
    @Environment(\.lcarsMetrics) private var metrics
    let menu: LCARSContextMenuState
    let containerSize: CGSize

    private let menuWidth: CGFloat = 220

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.opacity(0.25)
                .ignoresSafeArea()
                .onTapGesture { browser.dismissContextMenu() }

            LCARSContextMenuPanel(menu: menu)
                .id(menu.id)
                .frame(width: menuWidth)
                .offset(x: adjustedOrigin.x, y: adjustedOrigin.y)
        }
    }

    private var adjustedOrigin: CGPoint {
        let itemHeight = metrics.scaled(24)
        let headerHeight = metrics.scaled(28)
        let menuHeight = headerHeight + CGFloat(menu.items.count) * itemHeight + metrics.scaled(8)

        var x = menu.windowLocation.x + 6
        var y = containerSize.height - menu.windowLocation.y + 6

        x = min(max(x, 8), containerSize.width - menuWidth - 8)
        y = min(max(y, 8), containerSize.height - menuHeight - 8)
        return CGPoint(x: x, y: y)
    }
}

private struct LCARSContextMenuPanel: View {
    @EnvironmentObject private var browser: FileBrowserModel
    @Environment(\.lcarsMetrics) private var metrics
    let menu: LCARSContextMenuState

    var body: some View {
        VStack(spacing: 0) {
            Text(menu.header)
                .font(metrics.font(9, weight: .bold))
                .tracking(1)
                .foregroundStyle(.black)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, metrics.scaled(10))
                .padding(.vertical, metrics.scaled(6))
                .background(LCARSColors.amber)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: metrics.scaled(3)) {
                    ForEach(menu.items) { item in
                        if item.isSectionHeader {
                            Text(item.label)
                                .font(metrics.font(8, weight: .bold))
                                .tracking(1.2)
                                .foregroundStyle(LCARS.dim)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.top, metrics.scaled(2))
                        } else {
                            Button(item.label) {
                                browser.performContextAction(item.action)
                            }
                            .buttonStyle(LCARSButtonStyle(color: item.color, compact: true))
                            .disabled(!item.enabled)
                        }
                    }
                }
            }
            .frame(maxHeight: metrics.scaled(280))
            .padding(metrics.scaled(6))
        }
        .background(LCARS.panel)
        .clipShape(RoundedRectangle(cornerRadius: metrics.cornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: metrics.cornerRadius)
                .stroke(LCARSColors.orange, lineWidth: 2)
        )
        .shadow(color: LCARSColors.orange.opacity(0.25), radius: 8, y: 3)
        .textCase(.uppercase)
    }
}