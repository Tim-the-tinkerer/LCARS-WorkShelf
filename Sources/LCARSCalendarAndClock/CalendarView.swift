import LCARSChronometry
import SwiftUI
import LCARSControls

struct CalendarView: View {
    @ObservedObject var model: AppModel
    @Environment(\.lcarsMetrics) private var metrics

    var body: some View {
        VStack(spacing: metrics.scaled(10)) {
            monthNav
            weekdayHeader
            calendarGrid
            selectionPanel
        }
        .padding(.horizontal, metrics.scaled(4))
        .padding(.vertical, metrics.scaled(6))
    }

    private var monthNav: some View {
        HStack(spacing: metrics.scaled(8)) {
            navButton("«", help: "Previous year") { model.shiftYear(by: -1) }
            navButton("‹", help: "Previous month (⌘←)") { model.shiftMonth(by: -1) }

            Text(model.monthTitle)
                .font(metrics.font(16, weight: .bold))
                .tracking(1.8)
                .foregroundStyle(LCARSColors.amber)
                .frame(maxWidth: .infinity)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            navButton("›", help: "Next month (⌘→)") { model.shiftMonth(by: 1) }
            navButton("»", help: "Next year") { model.shiftYear(by: 1) }
        }
    }

    private func navButton(_ title: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(metrics.font(14, weight: .bold))
                .foregroundStyle(.black)
                .frame(width: metrics.scaled(34), height: metrics.scaled(28))
                .background(LCARSColors.orange, in: RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private var weekdayHeader: some View {
        HStack(spacing: metrics.scaled(4)) {
            ForEach(model.weekdaySymbols, id: \.self) { symbol in
                Text(symbol.uppercased())
                    .font(metrics.font(9, weight: .bold))
                    .tracking(0.6)
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, metrics.scaled(5))
                    .background(LCARSColors.salmon.opacity(0.9), in: Capsule())
            }
        }
    }

    private var calendarGrid: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: metrics.scaled(4)), count: 7)
        return LazyVGrid(columns: columns, spacing: metrics.scaled(4)) {
            ForEach(model.days) { day in
                DayCellView(
                    day: day,
                    isSelected: model.isSelected(day),
                    mode: model.mode
                ) {
                    model.selectDate(day.date)
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private var selectionPanel: some View {
        HStack(spacing: metrics.scaled(12)) {
            VStack(alignment: .leading, spacing: metrics.scaled(4)) {
                Text("EARTH DATE")
                    .font(metrics.font(7, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(LCARS.dim)
                Text(model.selectedEarthDateText.uppercased())
                    .font(metrics.font(12, weight: .bold))
                    .foregroundStyle(LCARSColors.cyan)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .trailing, spacing: metrics.scaled(4)) {
                Text("STARDATE")
                    .font(metrics.font(7, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(LCARS.dim)

                Button {
                    model.copySelectedStardate()
                } label: {
                    Text(Stardate.digits(from: model.selectedStardateText))
                        .font(metrics.monoFont(16, weight: .bold))
                        .foregroundStyle(LCARSColors.amber)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                }
                .buttonStyle(.plain)
                .help("Click to copy selected stardate")
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(metrics.scaled(12))
        .background(
            RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
                .fill(LCARS.display)
        )
        .overlay(
            RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
                .stroke(LCARSColors.orange.opacity(0.45), lineWidth: metrics.scaled(1.5))
        )
    }
}

struct DayCellView: View {
    @Environment(\.lcarsMetrics) private var metrics
    let day: StardateCalendarDay
    let isSelected: Bool
    let mode: StardateMode
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            VStack(spacing: metrics.scaled(2)) {
                HStack {
                    Text("\(day.dayNumber)")
                        .font(metrics.font(11, weight: .bold))
                        .foregroundStyle(dayNumberColor)
                    Spacer(minLength: 0)
                    if day.isToday {
                        Circle()
                            .fill(LCARSColors.amber)
                            .frame(width: metrics.scaled(5), height: metrics.scaled(5))
                    }
                }

                Spacer(minLength: 0)

                Text(day.stardateCompact)
                    .font(metrics.monoFont(mode == .tng ? 8.5 : 10, weight: .semibold))
                    .foregroundStyle(stardateColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.45)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(.horizontal, metrics.scaled(6))
            .padding(.vertical, metrics.scaled(5))
            .frame(maxWidth: .infinity, minHeight: metrics.scaled(52))
            .background(backgroundFill, in: RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
                    .stroke(borderColor, lineWidth: isSelected ? metrics.scaled(2) : 1)
            )
        }
        .buttonStyle(.plain)
        .help("\(day.stardateDay) · day \(String(format: "%03d", day.dayOfYear))")
    }

    private var dayNumberColor: Color {
        if isSelected { return .black }
        if day.isToday { return LCARSColors.amber }
        return day.isCurrentMonth ? LCARSColors.peach : LCARS.dim.opacity(0.55)
    }

    private var stardateColor: Color {
        if isSelected { return Color.black.opacity(0.85) }
        if !day.isCurrentMonth { return LCARS.dim.opacity(0.45) }
        return mode == .tng ? LCARSColors.cyan.opacity(0.9) : LCARSColors.lavender.opacity(0.95)
    }

    private var backgroundFill: Color {
        if isSelected { return LCARSColors.amber }
        if day.isToday { return LCARSColors.orange.opacity(0.22) }
        return day.isCurrentMonth ? LCARS.cell : LCARS.cellMuted
    }

    private var borderColor: Color {
        if isSelected { return LCARSColors.amber }
        if day.isToday { return LCARSColors.orange.opacity(0.7) }
        return Color.white.opacity(day.isCurrentMonth ? 0.06 : 0.03)
    }
}
