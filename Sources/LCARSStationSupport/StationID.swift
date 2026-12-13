import SwiftUI

public enum StationID: String, CaseIterable, Identifiable {
    case workShelf, fileManager, notebook, terminal, calendar, calculator, mail

    public var id: String { rawValue }
    public static let tools = allCases.filter { $0 != .workShelf }

    public var title: String {
        switch self {
        case .workShelf: "LCARS WorkShelf"
        case .fileManager: "LCARS File Manager"
        case .notebook: "LCARS Notebook"
        case .terminal: "LCARS Terminal"
        case .calendar: "LCARS Calendar and Clock"
        case .calculator: "LCARS Calculator"
        case .mail: "LCARS Mail"
        }
    }
}

private struct ActiveStationKey: FocusedValueKey {
    typealias Value = StationID
}

public extension FocusedValues {
    var lcarsStation: StationID? {
        get { self[ActiveStationKey.self] }
        set { self[ActiveStationKey.self] = newValue }
    }
}
