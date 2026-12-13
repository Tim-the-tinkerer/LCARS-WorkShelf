import AppKit
import SwiftUI
import LCARSControls

// MARK: - Dialog

enum LCARSSchematicWindowID {
    static let value = "lcars-vessel-schematic"
}

enum SchematicPresentation {
    case modal
    case detached
}

struct LCARSEnterpriseSchematicDialog: View {
    let containerSize: CGSize
    let onClose: () -> Void

    var body: some View {
        LCARSEnterpriseSchematicPanel(
            containerSize: containerSize,
            presentation: .modal,
            onClose: onClose
        )
    }
}

struct LCARSEnterpriseSchematicPanel: View {
    @EnvironmentObject private var browser: FileBrowserModel
    @Environment(\.lcarsMetrics) private var metrics

    let containerSize: CGSize
    let presentation: SchematicPresentation
    let onClose: () -> Void

    @State private var blueprint: NSImage?

    private var isDetached: Bool {
        presentation == .detached
    }

    private var dialogWidth: CGFloat {
        switch presentation {
        case .modal:
            max(640, containerSize.width - metrics.scaled(16))
        case .detached:
            containerSize.width
        }
    }

    private var dialogHeight: CGFloat {
        switch presentation {
        case .modal:
            max(480, containerSize.height - metrics.scaled(16))
        case .detached:
            containerSize.height
        }
    }

    private var sidePanelWidth: CGFloat {
        metrics.scaled(236)
    }

    private var contentHeight: CGFloat {
        max(120, dialogHeight - metrics.scaled(84))
    }

    private var centerPanelWidth: CGFloat {
        max(200, dialogWidth - (sidePanelWidth * 2) - metrics.scaled(28))
    }

    var body: some View {
        VStack(spacing: 0) {
            header

            HStack(alignment: .top, spacing: metrics.scaled(8)) {
                schematicSpecsPanel(metrics: metrics)
                    .frame(width: sidePanelWidth, height: contentHeight)

                blueprintPanel
                    .frame(width: centerPanelWidth, height: contentHeight)

                schematicDecksPanel(metrics: metrics)
                    .frame(width: sidePanelWidth, height: contentHeight)
            }
            .padding(.horizontal, metrics.scaled(10))
            .padding(.bottom, metrics.scaled(6))

            Text("PORT ELEVATION — GALAXY CLASS TECHNICAL REFERENCE · NCC-1701-D")
                .font(metrics.font(8.5, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(LCARS.dim)
                .padding(.bottom, metrics.scaled(8))
        }
        .frame(
            width: isDetached ? nil : dialogWidth,
            height: isDetached ? nil : dialogHeight
        )
        .frame(maxWidth: .infinity, maxHeight: isDetached ? .infinity : nil)
        .background(LCARS.panel)
        .modifier(SchematicDisplayChrome(isDetached: isDetached, cornerRadius: metrics.cornerRadius))
        .textCase(.uppercase)
        .background {
            if isDetached {
                MediaPlayerWindowIdentifier(id: LCARSSchematicWindowID.value)
            }
        }
        .onAppear(perform: loadBlueprint)
    }

    private var header: some View {
        HStack(spacing: metrics.scaled(8)) {
            VStack(alignment: .leading, spacing: metrics.scaled(2)) {
                Text("VESSEL SCHEMATIC")
                    .font(metrics.font(isDetached ? 16 : 14, weight: .bold))
                    .tracking(1.2)
                Text("GALAXY CLASS — REGISTRY NCC-1701-D")
                    .font(metrics.font(isDetached ? 10.5 : 9.5, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(LCARS.dim)
            }
            .foregroundStyle(.black)

            Spacer()

            if isDetached {
                Button("DOCK") {
                    browser.attachEnterpriseSchematic()
                }
                .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.cyan))
                .help("Return vessel schematic to main window")
            } else {
                Button("DETACH") {
                    browser.detachEnterpriseSchematic()
                }
                .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.cyan))
                .help("Open vessel schematic in a separate window")
            }

            Button("CLOSE") { onClose() }
                .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.orange))
        }
        .padding(.horizontal, metrics.scaled(14))
        .padding(.vertical, metrics.scaled(10))
        .background(LCARSColors.amber)
    }

    @ViewBuilder
    private var blueprintPanel: some View {
        ZStack {
            RoundedRectangle(cornerRadius: metrics.scaled(10))
                .fill(Color.white)

            if let blueprint {
                BlueprintFitView(image: blueprint, panelSize: CGSize(width: centerPanelWidth, height: contentHeight))
            } else {
                Text("SCHEMATIC DATA UNAVAILABLE")
                    .font(metrics.font(11, weight: .bold))
                    .foregroundStyle(LCARS.dim)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: metrics.scaled(10)))
        .overlay(
            RoundedRectangle(cornerRadius: metrics.scaled(10))
                .stroke(LCARSColors.blue, lineWidth: 1.5)
        )
    }

    private func loadBlueprint() {
        guard let url = EnterpriseDBlueprintLoader.imageURL else { return }
        blueprint = EnterpriseDBlueprintProcessor.displayImage(from: url)
    }
}

// MARK: - Blueprint scaling

private struct BlueprintFitView: View {
    let image: NSImage
    let panelSize: CGSize

    private var fittedSize: CGSize {
        let inset: CGFloat = 12
        let maxW = max(1, panelSize.width - inset * 2)
        let maxH = max(1, panelSize.height - inset * 2)
        let aspect = image.size.width / max(image.size.height, 1)
        let panelAspect = maxW / maxH

        if aspect > panelAspect {
            let width = maxW
            return CGSize(width: width, height: width / aspect)
        } else {
            let height = maxH
            return CGSize(width: height * aspect, height: height)
        }
    }

    var body: some View {
        Image(nsImage: image)
            .resizable()
            .interpolation(.high)
            .antialiased(true)
            .frame(width: fittedSize.width, height: fittedSize.height)
            .frame(width: panelSize.width, height: panelSize.height)
    }
}

enum EnterpriseDBlueprintLoader {
    static let resourceName = "enterprise-d-port-elevation"

    static var imageURL: URL? {
        LCARSResourceLocator.url(forResource: resourceName, withExtension: "jpg")
    }
}

// MARK: - Side panels

private struct SchematicSpecRow: View {
    let label: String
    let value: String
    let metrics: LCARSMetrics

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
            Spacer(minLength: metrics.scaled(4))
            Text(value)
                .foregroundStyle(LCARSColors.blue)
                .multilineTextAlignment(.trailing)
        }
        .font(metrics.font(9, weight: .semibold))
        .tracking(0.5)
        .padding(.vertical, metrics.scaled(3))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.white.opacity(0.05))
                .frame(height: 1)
        }
    }
}

private func schematicPanel<Content: View>(
    title: String,
    metrics: LCARSMetrics,
    @ViewBuilder content: () -> Content
) -> some View {
    VStack(alignment: .leading, spacing: metrics.scaled(6)) {
        Text(title)
            .font(metrics.font(10, weight: .bold))
            .tracking(1.4)
            .foregroundStyle(LCARSColors.orange)
            .padding(.bottom, metrics.scaled(4))
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(LCARSColors.orange.opacity(0.35))
                    .frame(height: 1)
            }

        content()
    }
    .padding(metrics.scaled(12))
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .background(LCARS.panel)
    .clipShape(RoundedRectangle(cornerRadius: metrics.scaled(10)))
    .overlay(
        RoundedRectangle(cornerRadius: metrics.scaled(10))
            .stroke(LCARSColors.orange, lineWidth: 1.5)
    )
}

private func schematicSpecsPanel(metrics: LCARSMetrics) -> some View {
    ScrollView {
        schematicPanel(title: "SPECIFICATIONS", metrics: metrics) {
            SchematicSpecRow(label: "REGISTRY", value: "NCC-1701-D", metrics: metrics)
            SchematicSpecRow(label: "CLASS", value: "GALAXY", metrics: metrics)
            SchematicSpecRow(label: "LENGTH", value: "642.5 M", metrics: metrics)
            SchematicSpecRow(label: "BEAM", value: "467.0 M", metrics: metrics)
            SchematicSpecRow(label: "HEIGHT", value: "145.8 M", metrics: metrics)
            SchematicSpecRow(label: "MASS", value: "4,960,000 MT", metrics: metrics)
            SchematicSpecRow(label: "DECKS", value: "42", metrics: metrics)
            SchematicSpecRow(label: "CREW", value: "1,014", metrics: metrics)
            SchematicSpecRow(label: "EVAC CAP", value: "15,000", metrics: metrics)
            SchematicSpecRow(label: "WARP CRUISE", value: "WARP 6", metrics: metrics)
            SchematicSpecRow(label: "WARP MAX", value: "9.6 / 12 HR", metrics: metrics)
            SchematicSpecRow(label: "IMPULSE", value: "CLASS 9", metrics: metrics)
            SchematicSpecRow(label: "SHIELDS", value: "MULTIPHASE", metrics: metrics)
            SchematicSpecRow(label: "ARMAMENT", value: "12 PHASER × 3 TORP", metrics: metrics)
            SchematicSpecRow(label: "COMMISSIONED", value: "2363", metrics: metrics)
            SchematicSpecRow(label: "SHIPYARD", value: "UTOPA PLANITIA", metrics: metrics)
        }
    }
}

private func schematicDecksPanel(metrics: LCARSMetrics) -> some View {
    ScrollView {
        VStack(alignment: .leading, spacing: metrics.scaled(10)) {
            schematicPanel(title: "PRIMARY DECKS", metrics: metrics) {
                schematicDeckText(metrics: metrics, """
                D01 — Main Bridge · Ready Room · Observation Lounge
                D02 — Conference · Ops Subsystems
                D03–04 — Senior Officer Quarters
                D05–06 — Crew Quarters · Mess Access
                D07–08 — Science Labs · Stellar Cartography
                D09 — Sickbay Complex · Bio-Labs
                D10 — Ten Forward · Holodecks 1–2
                D11–12 — Computer Core P-S · Transporters
                D13–14 — Cargo Bays 1–4 · Phaser Controls
                """)
            }

            schematicPanel(title: "SECONDARY DECKS", metrics: metrics) {
                schematicDeckText(metrics: metrics, """
                D15–16 — Dorsal Trunk · Battle Bridge · Torpedo Bays
                D17–24 — Engineering Support · Shuttle Maintenance
                D25–32 — Warp Core Monitoring · Plasma Conduits
                D33–35 — Environmental · Life Support
                D36 — Main Engineering · Warp Core Ejection
                D37–39 — Shuttlebay 2 · Shuttlebay 3 · Armory
                D40–42 — Aft Tractor · Deflector Subsystems
                """)
            }
        }
    }
}

private func schematicDeckText(metrics: LCARSMetrics, _ text: String) -> some View {
    Text(text)
        .font(metrics.font(8.5, weight: .medium))
        .tracking(0.4)
        .foregroundStyle(LCARSColors.peach)
        .lineSpacing(metrics.scaled(4))
        .fixedSize(horizontal: false, vertical: true)
}

private struct SchematicDisplayChrome: ViewModifier {
    let isDetached: Bool
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        if isDetached {
            content
        } else {
            content
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .stroke(LCARSColors.blue, lineWidth: 2)
                )
        }
    }
}