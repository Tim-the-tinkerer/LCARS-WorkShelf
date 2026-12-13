import SwiftUI

/// Standalone LCARS vessel schematic window.
struct DetachedEnterpriseSchematicView: View {
    @EnvironmentObject private var browser: FileBrowserModel
    @EnvironmentObject private var detachedWindows: DetachedWindowCoordinator

    var body: some View {
        GeometryReader { geometry in
            let metrics = LCARSMetrics.detachedEngineering(size: geometry.size)
            LCARSEnterpriseSchematicPanel(
                containerSize: geometry.size,
                presentation: .detached,
                onClose: { browser.closeEnterpriseSchematic() }
            )
            .environment(\.lcarsMetrics, metrics)
            .environment(\.lcarsDetachedPlayer, true)
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
        }
        .frame(minWidth: 900, minHeight: 640)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LCARS.black)
        .onAppear {
            SchematicWindowController.applyLayout()
        }
        .onDisappear {
            if detachedWindows.enterpriseSchematicDetached {
                browser.enterpriseSchematicWindowClosed()
            }
        }
    }
}