import SwiftUI
import LCARSControls

struct LCARSEmptyStateView: View {
    @Environment(\.lcarsMetrics) private var metrics
    let kind: LCARSEmptyStateKind

    private var title: String {
        switch kind {
        case .none: ""
        case .scanning: "SCANNING SECTOR"
        case .emptySector: "NO DATA IN THIS SECTOR"
        case .emptyTrash: "TRASH CONTAINMENT EMPTY"
        case .noMatches: "NO MATCHING SIGNALS"
        case .loadFailed: "SECTOR ACCESS FAILURE"
        }
    }

    private var subtitle: String {
        switch kind {
        case .none: ""
        case .scanning: "SUBSPACE SENSORS ACQUIRING DIRECTORY CONTENTS..."
        case .emptySector: "THIS DIRECTORY CONTAINS NO ENTRIES ON RECORD"
        case .emptyTrash: "NO DELETED OBJECTS IN CONTAINMENT FIELD"
        case .noMatches: "FILTER PARAMETERS RETURNED ZERO RESULTS"
        case .loadFailed(let message): message
        }
    }

    private var isFailure: Bool {
        if case .loadFailed = kind { return true }
        return false
    }

    var body: some View {
        VStack(spacing: metrics.scaled(10)) {
            Text(kind == .scanning ? "◎" : "◇")
                .font(metrics.font(28, weight: .bold))
                .foregroundStyle(isFailure ? LCARSColors.red : LCARSColors.amber)
                .opacity(kind == .scanning ? 0.85 : 0.65)

            Text(title)
                .font(metrics.font(12, weight: .bold))
                .tracking(1.6)
                .foregroundStyle(isFailure ? LCARSColors.red : LCARSColors.orange)

            Text(subtitle)
                .font(metrics.font(9, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(LCARS.dim)
                .multilineTextAlignment(.center)
                .frame(maxWidth: metrics.scaled(280))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(metrics.scaled(20))
    }
}