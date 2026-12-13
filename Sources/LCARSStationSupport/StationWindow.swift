import SwiftUI

@MainActor
public struct StationWindow<Content: View>: Scene {
    private let station: StationID
    private let minimumSize: CGSize
    private let defaultSize: CGSize
    private let content: () -> Content

    public init(
        _ station: StationID,
        minimumSize: CGSize,
        defaultSize: CGSize,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.station = station
        self.minimumSize = minimumSize
        self.defaultSize = defaultSize
        self.content = content
    }

    public var body: some Scene {
        Window(station.title, id: station.rawValue) {
            content()
                .frame(minWidth: minimumSize.width, minHeight: minimumSize.height)
                .focusedSceneValue(\.lcarsStation, station)
        }
        .defaultSize(width: defaultSize.width, height: defaultSize.height)
        .windowResizability(.contentMinSize)
    }
}
