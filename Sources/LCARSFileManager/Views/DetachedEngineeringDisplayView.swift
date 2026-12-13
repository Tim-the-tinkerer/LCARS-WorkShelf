import SwiftUI

/// Standalone LCARS engineering display window — shares telemetry state with the main browser.
struct DetachedEngineeringDisplayView: View {
    @EnvironmentObject private var browser: FileBrowserModel
    @EnvironmentObject private var detachedWindows: DetachedWindowCoordinator

    var body: some View {
        GeometryReader { geometry in
            let metrics = LCARSMetrics.detachedEngineering(size: geometry.size)
            LCARSEngineeringDisplayPanel(
                containerSize: geometry.size,
                presentation: .detached,
                onClose: { browser.closeEngineeringDisplay() }
            )
            .environment(\.lcarsMetrics, metrics)
            .environment(\.lcarsDetachedPlayer, true)
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
        }
        .frame(minWidth: 900, minHeight: 640)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LCARS.black)
        .onAppear {
            EngineeringWindowController.applyLayout()
        }
        .onDisappear {
            if detachedWindows.engineeringDisplayDetached {
                browser.engineeringDisplayWindowClosed()
            }
        }
    }
}