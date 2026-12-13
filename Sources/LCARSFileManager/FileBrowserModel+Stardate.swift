import LCARSChronometry
import Foundation

// MARK: - Stardate clock (ChronometerStore)

extension FileBrowserModel {
    func setStardateMode(_ mode: StardateMode) {
        chronometer.setMode(mode)
    }

    func setStardateUseUTC(_ useUTC: Bool) {
        chronometer.setUseUTC(useUTC)
    }
}
