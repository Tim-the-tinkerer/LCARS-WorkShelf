import SwiftUI

enum ContextMenuBuilder {
    static func items(from build: ContextMenuBuild) -> (header: String, items: [LCARSContextMenuItem]) {
        (build.header, build.items.map(item(from:)))
    }

    static func item(from spec: ContextMenuSpec) -> LCARSContextMenuItem {
        LCARSContextMenuItem(
            label: spec.label,
            color: spec.tint.lcarsColor,
            action: spec.action,
            enabled: spec.enabled,
            isSectionHeader: spec.isSectionHeader
        )
    }
}

extension ContextMenuTint {
    var lcarsColor: Color {
        switch self {
        case .blue: return .lcarsBlue
        case .cyan: return .lcarsCyan
        case .lavender: return .lcarsLavender
        case .peach: return .lcarsPeach
        case .magenta: return .lcarsMagenta
        case .red: return .lcarsRed
        case .salmon: return .lcarsSalmon
        case .amber: return .lcarsAmber
        case .purple: return .lcarsPurple
        case .orange: return .lcarsOrange
        }
    }
}
