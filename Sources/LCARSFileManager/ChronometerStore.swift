import LCARSChronometry
import Foundation

/// Live stardate clock, isolated so 1 Hz ticks do not invalidate file-browser views.
@MainActor
final class ChronometerStore: ObservableObject {
    @Published var stardateMode = StardateSettingsStore.loadMode()
    @Published var stardateUseUTC = StardateSettingsStore.loadUseUTC()
    @Published private(set) var stardate = Stardate.format(
        mode: StardateSettingsStore.loadMode(),
        useUTC: StardateSettingsStore.loadUseUTC()
    )

    func refresh(at now: Date = Date()) {
        stardate = Stardate.format(mode: stardateMode, from: now, useUTC: stardateUseUTC)
    }

    func setMode(_ mode: StardateMode) {
        guard stardateMode != mode else { return }
        stardateMode = mode
        StardateSettingsStore.saveMode(mode)
        refresh()
    }

    func setUseUTC(_ useUTC: Bool) {
        guard stardateUseUTC != useUTC else { return }
        stardateUseUTC = useUTC
        StardateSettingsStore.saveUseUTC(useUTC)
        refresh()
    }
}
