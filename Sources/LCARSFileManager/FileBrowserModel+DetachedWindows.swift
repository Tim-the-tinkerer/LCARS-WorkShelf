import Foundation

// MARK: - Detached engineering / schematic windows (orchestrates DetachedWindowCoordinator)

extension FileBrowserModel {
    func showEnterpriseSchematic() {
        dismissContextMenu()
        LCARSSoundEffect.tap(alert: alertMode).play()
        if applySchematicSession({ $0.reassertIfDetached() }) {
            setStatus("VESSEL SCHEMATIC — DETACHED")
            return
        }
        if engineeringDisplayDetached {
            _ = applySchematicSession {
                $0.detach()
                return true
            }
            setStatus("VESSEL SCHEMATIC — NCC-1701-D")
            return
        }
        activeDialog = .enterpriseSchematic
        setStatus("VESSEL SCHEMATIC — NCC-1701-D")
    }

    func detachEnterpriseSchematic() {
        guard activeDialog == .enterpriseSchematic, !enterpriseSchematicDetached else { return }
        activeDialog = nil
        _ = applySchematicSession {
            $0.detach()
            return true
        }
        setStatus("VESSEL SCHEMATIC DETACHED")
    }

    func attachEnterpriseSchematic() {
        guard enterpriseSchematicDetached else { return }
        _ = applySchematicSession {
            $0.attach()
            return true
        }
        activeDialog = .enterpriseSchematic
        SchematicWindowController.closeDetachedSchematic()
        setStatus("VESSEL SCHEMATIC DOCKED")
    }

    func closeEnterpriseSchematic() {
        if enterpriseSchematicDetached {
            _ = applySchematicSession {
                $0.closedExternally()
                return true
            }
            SchematicWindowController.closeDetachedSchematic()
        } else if activeDialog == .enterpriseSchematic {
            activeDialog = nil
        }
        setStatus("VESSEL SCHEMATIC CLOSED")
    }

    func enterpriseSchematicWindowClosed() {
        guard enterpriseSchematicDetached else { return }
        _ = applySchematicSession {
            $0.closedExternally()
            return true
        }
        setStatus("VESSEL SCHEMATIC CLOSED")
    }

    func showEngineeringDisplay() {
        dismissContextMenu()
        LCARSSoundEffect.tap(alert: alertMode).play()
        if applyEngineeringSession({ $0.reassertIfDetached() }) {
            setStatus("ENGINEERING DISPLAY — DETACHED")
            return
        }
        activeDialog = .engineeringDisplay
        setStatus("ENGINEERING DISPLAY — SYSTEMS MONITOR")
        Task { await refreshEngineeringTelemetry() }
    }

    func detachEngineeringDisplay() {
        guard activeDialog == .engineeringDisplay, !engineeringDisplayDetached else { return }
        activeDialog = nil
        _ = applyEngineeringSession {
            $0.detach()
            return true
        }
        setStatus("ENGINEERING DISPLAY DETACHED")
    }

    func attachEngineeringDisplay() {
        guard engineeringDisplayDetached else { return }
        _ = applyEngineeringSession {
            $0.attach()
            return true
        }
        activeDialog = .engineeringDisplay
        EngineeringWindowController.closeDetachedEngineering()
        setStatus("ENGINEERING DISPLAY DOCKED")
        Task { await refreshEngineeringTelemetry() }
    }

    func applyEngineeringClosedFromMain() {
        if engineeringDisplayDetached {
            _ = applyEngineeringSession {
                $0.closedExternally()
                return true
            }
            EngineeringWindowController.closeDetachedEngineering()
        } else if activeDialog == .engineeringDisplay {
            activeDialog = nil
        }
    }

    @discardableResult
    func applyEngineeringSession(_ body: (inout DetachedWindowSession) -> Bool) -> Bool {
        detachedWindows.applyEngineeringSession(body)
    }

    @discardableResult
    func applySchematicSession(_ body: (inout DetachedWindowSession) -> Bool) -> Bool {
        detachedWindows.applySchematicSession(body)
    }
}
