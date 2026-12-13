import LCARSChronometry
import SwiftUI
import LCARSControls

struct ClockView: View {
    @ObservedObject var model: AppModel
    @Environment(\.lcarsMetrics) private var metrics

    var body: some View {
        VStack(spacing: metrics.scaled(16)) {
            Spacer(minLength: 0)

            Text("STARDATE")
                .font(metrics.font(12, weight: .bold))
                .tracking(3.5)
                .foregroundStyle(LCARS.dim)

            Button {
                model.copyLiveStardate()
            } label: {
                Text(Stardate.digits(from: model.liveStardateText))
                    .font(metrics.monoFont(model.mode == .tng ? 28 : 30, weight: .bold))
                    .foregroundStyle(LCARSColors.amber)
                    .lineLimit(1)
                    .minimumScaleFactor(0.45)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, metrics.scaled(18))
                    .padding(.horizontal, metrics.scaled(16))
                    .background(
                        RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
                            .fill(LCARS.display)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
                            .stroke(LCARSColors.orange.opacity(0.55), lineWidth: metrics.scaled(2))
                    )
                    .shadow(color: LCARSColors.amber.opacity(0.12), radius: metrics.scaled(12))
            }
            .buttonStyle(.plain)
            .help("Click to copy stardate")

            hmsBlocks

            Spacer(minLength: 0)
        }
        .padding(.horizontal, metrics.scaled(8))
        .padding(.vertical, metrics.scaled(8))
    }

    private var hmsBlocks: some View {
        HStack(spacing: metrics.scaled(10)) {
            timeBlock(title: "HOURS", value: model.liveHour, color: LCARSColors.blue)
            colon
            timeBlock(title: "MINUTES", value: model.liveMinute, color: LCARSColors.cyan)
            colon
            timeBlock(title: "SECONDS", value: model.liveSecond, color: LCARSColors.lavender)
        }
    }

    private var colon: some View {
        Text(":")
            .font(metrics.monoFont(22, weight: .bold))
            .foregroundStyle(LCARSColors.orange)
            .padding(.top, metrics.scaled(10))
    }

    private func timeBlock(title: String, value: String, color: Color) -> some View {
        VStack(spacing: metrics.scaled(4)) {
            Text(title)
                .font(metrics.font(7, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(LCARS.dim)
            Text(value)
                .font(metrics.monoFont(26, weight: .bold))
                .foregroundStyle(.black)
                .frame(minWidth: metrics.scaled(64))
                .padding(.horizontal, metrics.scaled(10))
                .padding(.vertical, metrics.scaled(8))
                .background(color, in: RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous))
        }
    }
}
