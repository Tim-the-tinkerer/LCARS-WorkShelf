import LCARSControls
import AppKit
import SwiftUI
import LCARSStationSupport

struct VisualItem: Equatable, Identifiable {
    var id: String { source + caption }
    let caption: String
    let source: String
}

@MainActor
final class VisualViewer: ObservableObject {
    static let shared = VisualViewer()

    @Published private(set) var items: [VisualItem] = []
    @Published private(set) var index = 0
    @Published var isOpen = false

    var current: VisualItem? {
        items.indices.contains(index) ? items[index] : nil
    }

    var status: String {
        guard !items.isEmpty else { return "NO SIGNAL" }
        return "\(index + 1) OF \(items.count)  ·  ESC TO CLOSE"
    }

    func open(source: String, caption: String, in markdown: String) {
        let gallery = Self.gallery(in: markdown)
        if let match = gallery.firstIndex(where: { $0.source == source }) {
            items = gallery
            index = match
        } else {
            items = [VisualItem(caption: caption, source: source)]
            index = 0
        }
        isOpen = true
    }

    func close() {
        isOpen = false
    }

    func next() {
        guard !items.isEmpty else { return }
        index = (index + 1) % items.count
    }

    func previous() {
        guard !items.isEmpty else { return }
        index = (index - 1 + items.count) % items.count
    }

    static func gallery(in markdown: String) -> [VisualItem] {
        Markdown.parse(markdown).compactMap { block in
            guard case .image(let alt, let source) = block else { return nil }
            let caption = alt.trimmingCharacters(in: .whitespacesAndNewlines)
            return VisualItem(caption: caption.isEmpty ? "UNTITLED VISUAL" : caption, source: source)
        }
    }
}

struct VisualViewerOverlay: View {
    @ObservedObject var viewer = VisualViewer.shared
    @Environment(\.lcarsMetrics) private var metrics

    var body: some View {
        if viewer.isOpen, let item = viewer.current {
            ZStack {
                Color.black.opacity(0.88)
                    .ignoresSafeArea()
                    .onTapGesture { viewer.close() }

                VStack(spacing: metrics.scaled(8)) {
                    HStack(spacing: metrics.scaled(8)) {
                        Text("VISUAL")
                            .font(metrics.font(11, weight: .bold))
                            .tracking(1.4)
                            .foregroundStyle(.black)
                            .padding(.leading, metrics.scaled(14))
                            .padding(.vertical, metrics.scaled(8))
                            .frame(minWidth: metrics.scaled(90), alignment: .leading)
                            .background(
                                LCARSColors.orange,
                                in: UnevenRoundedRectangle(
                                    topLeadingRadius: 0,
                                    bottomLeadingRadius: metrics.scaled(18),
                                    bottomTrailingRadius: 0,
                                    topTrailingRadius: 0
                                )
                            )

                        Text(item.caption.uppercased())
                            .font(metrics.font(12, weight: .bold))
                            .tracking(0.6)
                            .foregroundStyle(.black)
                            .lineLimit(1)
                            .padding(.horizontal, metrics.scaled(14))
                            .frame(maxWidth: .infinity, minHeight: metrics.scaled(34), alignment: .leading)
                            .background(LCARSColors.amber, in: Capsule())

                        Button("PREV") { viewer.previous() }
                            .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.salmon))
                        Button("NEXT") { viewer.next() }
                            .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.amber))
                        Button("CLOSE") { viewer.close() }
                            .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.orange))
                    }

                    expandedImage(item)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .onTapGesture { viewer.close() }

                    HStack(spacing: metrics.scaled(8)) {
                        Text("OPS")
                            .font(metrics.font(8, weight: .bold))
                            .tracking(1.2)
                            .foregroundStyle(.black)
                            .padding(.horizontal, metrics.scaled(12))
                            .padding(.vertical, metrics.scaled(6))
                            .background(
                                LCARSColors.salmon,
                                in: UnevenRoundedRectangle(
                                    topLeadingRadius: 0,
                                    bottomLeadingRadius: 0,
                                    bottomTrailingRadius: 0,
                                    topTrailingRadius: metrics.scaled(16)
                                )
                            )
                        Text(viewer.status)
                            .font(metrics.font(8, weight: .bold))
                            .tracking(0.6)
                            .foregroundStyle(LCARSColors.amber)
                        Spacer()
                    }
                }
                .padding(metrics.scaled(16))
            }
            .background { StationKeyMonitor(handleKey) }
        }
    }

    @ViewBuilder
    private func expandedImage(_ item: VisualItem) -> some View {
        if let remote = LCARSMedia.remoteURL(for: item.source) {
            AsyncImage(url: remote) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().scaledToFit()
                case .empty:
                    ProgressView().tint(LCARSColors.orange)
                default:
                    Text("NO SIGNAL")
                        .font(metrics.font(14, weight: .bold))
                        .foregroundStyle(LCARS.alertRed)
                }
            }
        } else if let image = LCARSMedia.image(for: item.source) {
            Image(nsImage: image)
                .resizable()
                .scaledToFit()
                .overlay(
                    Rectangle().stroke(LCARSColors.orange, lineWidth: 2)
                )
        } else {
            Text("NO SIGNAL")
                .font(metrics.font(14, weight: .bold))
                .foregroundStyle(LCARS.alertRed)
        }
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        switch event.keyCode {
        case 53:
            viewer.close()
        case 123:
            viewer.previous()
        case 124:
            viewer.next()
        default:
            return false
        }
        return true
    }
}
