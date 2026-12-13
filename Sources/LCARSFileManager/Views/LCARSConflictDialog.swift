import SwiftUI
import LCARSControls

struct LCARSConflictDialog: View {
    @Environment(\.lcarsMetrics) private var metrics
    let title: String
    let message: String
    let onKeepBoth: () -> Void
    let onReplace: () -> Void
    let onSkip: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Text(title)
                .font(metrics.font(12, weight: .bold))
                .tracking(1.2)
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(metrics.scaled(12))
                .background(LCARSColors.amber)

            Text(message)
                .font(metrics.font(10, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(LCARSColors.peach)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(metrics.scaled(14))

            VStack(spacing: metrics.scaled(6)) {
                Button("KEEP BOTH", action: onKeepBoth)
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.blue))
                    .frame(maxWidth: .infinity)
                Button("REPLACE", action: onReplace)
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.orange))
                    .frame(maxWidth: .infinity)
                Button("SKIP CONFLICTS", action: onSkip)
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.cyan))
                    .frame(maxWidth: .infinity)
                Button("CANCEL", action: onCancel)
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARS.dim))
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, metrics.scaled(14))
            .padding(.bottom, metrics.scaled(14))
        }
        .frame(maxWidth: .infinity)
        .background(LCARS.panel)
        .clipShape(RoundedRectangle(cornerRadius: metrics.cornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: metrics.cornerRadius)
                .stroke(LCARSColors.amber, lineWidth: 2)
        )
    }
}