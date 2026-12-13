import Foundation

/// Engineering / schematic detach sessions — owned by `FileBrowserModel`.
@MainActor
final class DetachedWindowCoordinator: ObservableObject {
    @Published var engineeringDisplayDetached = false
    @Published var engineeringDisplayDetachToken = 0
    @Published var engineeringDisplayTab: EngineeringDisplayTab = .systems
    @Published var enterpriseSchematicDetached = false
    @Published var enterpriseSchematicDetachToken = 0

    var engineeringSession: DetachedWindowSession {
        get {
            DetachedWindowSession(
                isDetached: engineeringDisplayDetached,
                openToken: engineeringDisplayDetachToken
            )
        }
        set {
            engineeringDisplayDetached = newValue.isDetached
            engineeringDisplayDetachToken = newValue.openToken
        }
    }

    var schematicSession: DetachedWindowSession {
        get {
            DetachedWindowSession(
                isDetached: enterpriseSchematicDetached,
                openToken: enterpriseSchematicDetachToken
            )
        }
        set {
            enterpriseSchematicDetached = newValue.isDetached
            enterpriseSchematicDetachToken = newValue.openToken
        }
    }

    @discardableResult
    func applyEngineeringSession(_ body: (inout DetachedWindowSession) -> Bool) -> Bool {
        var session = engineeringSession
        let result = body(&session)
        engineeringSession = session
        return result
    }

    @discardableResult
    func applySchematicSession(_ body: (inout DetachedWindowSession) -> Bool) -> Bool {
        var session = schematicSession
        let result = body(&session)
        schematicSession = session
        return result
    }
}
