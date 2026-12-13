import LCARSControls
import Foundation

/// Alert posture, sound/voice, and list-density prefs — owned by `FileBrowserModel`.
@MainActor
final class AlertAndInterfaceSettingsController: ObservableObject {
    @Published var alertMode: LCARSAlertMode = .nominal
    @Published var alertPosture: LCARSAlertPosture = .nominal
    var transientAlertMode: LCARSAlertMode = .nominal
    @Published var soundEnabled = LCARSIdentitySettingsStore.loadSoundEnabled()
    @Published var voiceEnabled = LCARSIdentitySettingsStore.loadVoiceEnabled()
    @Published var listDensity = ListViewSettingsStore.loadDensity()

    var isAlertPostureActive: Bool {
        alertPosture != .nominal
    }

    func refreshAlertMode() {
        let mode = LCARSAlertResolver.effectiveMode(
            posture: alertPosture,
            transient: transientAlertMode
        )
        guard alertMode != mode else { return }
        alertMode = mode
    }

    func applyTransientMode(_ mode: LCARSAlertMode) {
        if transientAlertMode != mode { transientAlertMode = mode }
        refreshAlertMode()
    }

    func applyPosture(_ posture: LCARSAlertPosture) {
        alertPosture = posture
        refreshAlertMode()
    }

    func setListDensity(_ density: ListDensity) {
        guard listDensity != density else { return }
        listDensity = density
        ListViewSettingsStore.saveDensity(density)
    }

    func applySoundEnabled(_ enabled: Bool) {
        soundEnabled = enabled
        LCARSIdentitySettingsStore.saveSoundEnabled(enabled)
    }

    func applyVoiceEnabled(_ enabled: Bool) {
        voiceEnabled = enabled
        LCARSIdentitySettingsStore.saveVoiceEnabled(enabled)
    }
}
