import LCARSControls
import LCARSChronometry
import AppKit
import SwiftUI
import WebKit

struct MessageListView: View {
    @ObservedObject var store: MailStore
    @Environment(\.lcarsMetrics) private var metrics
    var searchFocused: FocusState<Bool>.Binding

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.scaled(6)) {
            HStack(spacing: metrics.scaled(6)) {
                Text("BUFFER")
                    .font(metrics.font(9, weight: .bold))
                    .tracking(1.4)
                    .foregroundStyle(.black)
                    .padding(.horizontal, metrics.scaled(10))
                    .padding(.vertical, metrics.scaled(4))
                    .background(LCARSColors.blue, in: Capsule())

                TextField("SCAN", text: $store.searchText)
                    .textFieldStyle(.plain)
                    .focused(searchFocused)
                    .font(metrics.monoFont(10))
                    .foregroundStyle(LCARSColors.amber)
                    .padding(.horizontal, metrics.scaled(8))
                    .padding(.vertical, metrics.scaled(4))
                    .background(LCARS.display, in: Capsule())
                    .overlay(Capsule().stroke(LCARSColors.orange.opacity(0.4), lineWidth: 1))

                Button("ALL READ") { Task { await store.markAllRead() } }
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.peach, compact: true))
                    .disabled(store.unreadCount == 0)
                    .opacity(store.unreadCount == 0 ? 0.4 : 1)
                Button("PURGE ALL") { store.requestPurgeAll() }
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.salmon, compact: true))
                    .disabled(store.headers.isEmpty)
                    .opacity(store.headers.isEmpty ? 0.4 : 1)
            }

            if store.visibleHeaders.isEmpty {
                Text(store.searchText.isEmpty ? "NO TRANSMISSIONS IN SECTOR" : "SCAN RETURNED ZERO")
                    .font(metrics.font(8, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(LCARS.dim)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(.top, metrics.scaled(10))
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: metrics.scaled(4)) {
                            ForEach(Array(store.visibleHeaders.enumerated()), id: \.element.id) { index, header in
                                messageRow(header, color: LCARS.railColor(at: index))
                                    .id(header.id)
                            }
                        }
                    }
                    .onChange(of: store.selectedMessageID) { id in
                        if let id {
                            withAnimation(.easeOut(duration: 0.15)) {
                                proxy.scrollTo(id, anchor: .center)
                            }
                        }
                    }
                }
            }
        }
        .padding(.top, metrics.scaled(2))
    }

    private func messageRow(_ header: MailHeader, color: Color) -> some View {
        let selected = header.id == store.selectedMessageID
        return Button {
            Task { await store.selectMessage(header) }
        } label: {
            VStack(alignment: .leading, spacing: metrics.scaled(2)) {
                HStack(spacing: metrics.scaled(6)) {
                    Circle()
                        .fill(header.flags.seen ? Color.clear : Color.black)
                        .frame(width: metrics.scaled(7), height: metrics.scaled(7))
                        .overlay(Circle().stroke(Color.black.opacity(0.55), lineWidth: 1))
                    Text(header.fromLine)
                        .font(metrics.font(header.flags.seen ? 8.5 : 9, weight: header.flags.seen ? .semibold : .bold))
                        .foregroundStyle(.black)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if header.flags.flagged {
                        Text("⚑")
                            .font(metrics.font(8, weight: .bold))
                            .foregroundStyle(.black)
                    }
                    if header.hasAttachment {
                        Text("■")
                            .font(metrics.font(8, weight: .bold))
                            .foregroundStyle(.black.opacity(0.7))
                    }
                    Text(Stardate.formatDay(mode: store.stardateMode, from: header.date, useUTC: store.useUTC))
                        .font(metrics.monoFont(7.5, weight: .semibold))
                        .foregroundStyle(.black.opacity(0.7))
                }
                Text(header.subjectLine)
                    .font(metrics.font(9, weight: header.flags.seen ? .medium : .bold))
                    .foregroundStyle(.black)
                    .lineLimit(1)
                if !header.snippet.isEmpty {
                    Text(header.snippet)
                        .font(metrics.font(7.5, weight: .medium))
                        .foregroundStyle(.black.opacity(0.65))
                        .lineLimit(2)
                }
            }
            .padding(.horizontal, metrics.scaled(10))
            .padding(.vertical, metrics.scaled(7))
            .background(
                (selected ? color : color.opacity(header.flags.seen ? 0.55 : 0.88)),
                in: RoundedRectangle(cornerRadius: metrics.scaled(12), style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: metrics.scaled(12), style: .continuous)
                    .stroke(selected ? Color.white.opacity(0.35) : Color.clear, lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Open") { Task { await store.selectMessage(header) } }
            Button(header.flags.seen ? "Mark Unread" : "Mark Read") {
                Task { await store.toggleRead(header) }
            }
            Button(header.flags.flagged ? "Clear Flag" : "Flag") {
                Task { await store.toggleFlag(header) }
            }
            Divider()
            Button("Reply") {
                Task {
                    await store.selectMessage(header)
                    store.beginCompose(.reply)
                }
            }
            if !store.filingDestinations.isEmpty {
                Divider()
                Button("Move to Folder…") {
                    store.requestMoveToFolder(for: header)
                }
            }
            Button("Move to Spam") {
                Task {
                    await store.selectMessage(header)
                    await store.moveSelectedToSpam()
                }
            }
            Button("Purge", role: .destructive) {
                Task {
                    await store.selectMessage(header)
                    store.requestPurge()
                }
            }
        }
    }
}

struct MessageReaderView: View {
    @ObservedObject var store: MailStore
    @Environment(\.lcarsMetrics) private var metrics

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.scaled(6)) {
            if let header = store.selectedHeader {
                headerBlock(header)
                toolbar
                if let error = store.bodyError {
                    Text(error.uppercased())
                        .font(metrics.font(9, weight: .bold))
                        .foregroundStyle(LCARS.alertRed)
                        .textSelection(.enabled)
                }
                if let body = store.body {
                    content(body)
                    if !body.attachments.isEmpty {
                        attachments(body.attachments)
                    }
                } else if store.bodyError == nil {
                    Text("ACQUIRING PAYLOAD…")
                        .font(metrics.font(9, weight: .bold))
                        .foregroundStyle(LCARS.dim)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            } else {
                emptyState
            }
        }
        .padding(metrics.scaled(10))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
                .fill(LCARS.display)
        )
        .overlay(
            RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
                .stroke(LCARSColors.orange.opacity(0.45), lineWidth: metrics.scaled(1.5))
        )
    }

    private func headerBlock(_ header: MailHeader) -> some View {
        VStack(alignment: .leading, spacing: metrics.scaled(4)) {
            HStack(alignment: .firstTextBaseline) {
                Text(header.subjectLine.uppercased())
                    .font(metrics.font(16, weight: .bold))
                    .tracking(0.6)
                    .foregroundStyle(LCARSColors.amber)
                    .textSelection(.enabled)
                Spacer()
                Text(Stardate.format(mode: store.stardateMode, from: header.date, useUTC: store.useUTC))
                    .font(metrics.monoFont(8, weight: .semibold))
                    .foregroundStyle(LCARSColors.cyan)
            }
            metaRow("ORIGIN", header.from.map(\.formatted).joined(separator: ", "))
            metaRow("DEST", header.to.map(\.formatted).joined(separator: ", "))
            if !header.cc.isEmpty {
                metaRow("CC", header.cc.map(\.formatted).joined(separator: ", "))
            }
            metaRow("EARTH", Stardate.earthStamp(from: header.date, useUTC: store.useUTC))
        }
    }

    private func metaRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: metrics.scaled(8)) {
            Text(label)
                .font(metrics.font(7, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(LCARS.dim)
                .frame(width: metrics.scaled(52), alignment: .leading)
            Text(value.isEmpty ? "—" : value)
                .font(metrics.monoFont(10))
                .foregroundStyle(LCARSColors.peach)
                .textSelection(.enabled)
                .lineLimit(2)
        }
    }

    private var toolbar: some View {
        HStack(spacing: metrics.scaled(5)) {
            Button("REPLY") { store.beginCompose(.reply) }
                .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.amber, compact: true))
            Button("ALL") { store.beginCompose(.replyAll) }
                .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.peach, compact: true))
            Button("RELAY") { store.beginCompose(.forward) }
                .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.lavender, compact: true))
            Button(store.selectedHeader?.flags.seen == true ? "UNREAD" : "READ") {
                Task { await store.toggleRead() }
            }
            .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.cyan, compact: true))
            Button(store.selectedHeader?.flags.flagged == true ? "UNFLAG" : "FLAG") {
                Task { await store.toggleFlag() }
            }
            .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.magenta, compact: true))
            Button("COPY") { store.copySelected() }
                .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.blue, compact: true))
            Button("FILE") { store.requestMoveToFolder() }
                .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.peach, compact: true))
                .disabled(store.filingDestinations.isEmpty)
                .help("Move to a folder you created (⇧⌘M)")
            Button("SPAM") { Task { await store.moveSelectedToSpam() } }
                .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.magenta, compact: true))
                .disabled(store.spamFolder == nil)
            Button("PURGE") { store.requestPurge() }
                .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.salmon, compact: true))
            Spacer()
            if store.body?.html != nil {
                Button(store.allowRemoteVisuals ? "VISUALS ON" : "VISUALS OFF") {
                    store.allowRemoteVisuals.toggle()
                }
                .buttonStyle(LCARSToolbarButtonStyle(
                    color: store.allowRemoteVisuals ? LCARS.alertYellow : LCARS.dim,
                    compact: true
                ))
            }
        }
    }

    @ViewBuilder
    private func content(_ body: MailBody) -> some View {
        if store.readerMode == .visual, let html = body.html, !html.isEmpty {
            MailHTMLView(html: html, allowRemote: store.allowRemoteVisuals)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                Text(body.text.isEmpty ? "NO PLAINTEXT PAYLOAD" : body.text)
                    .font(metrics.monoFont(12))
                    .foregroundStyle(body.text.isEmpty ? LCARS.dim : LCARSColors.amber)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .shadow(color: LCARSColors.amber.opacity(0.12), radius: metrics.scaled(6))
            }
        }
    }

    private func attachments(_ items: [MailAttachment]) -> some View {
        VStack(alignment: .leading, spacing: metrics.scaled(4)) {
            Text("ATTACHMENTS")
                .font(metrics.font(7, weight: .bold))
                .tracking(1.0)
                .foregroundStyle(LCARS.dim)
            ForEach(items) { item in
                HStack {
                    Text(item.filename.uppercased())
                        .font(metrics.font(8, weight: .bold))
                        .foregroundStyle(.black)
                    Text(byteLabel(item.size))
                        .font(metrics.monoFont(7))
                        .foregroundStyle(.black.opacity(0.65))
                    Spacer()
                    Button("STORE") { store.saveAttachment(item) }
                        .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.cyan, compact: true))
                }
                .padding(.horizontal, metrics.scaled(10))
                .padding(.vertical, metrics.scaled(5))
                .background(LCARSColors.peach, in: Capsule())
            }
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: metrics.scaled(10)) {
            Text("SUBSPACE COMMS")
                .font(metrics.font(18, weight: .bold))
                .tracking(1.6)
                .foregroundStyle(LCARSColors.orange)
            Text("Select a transmission from the buffer, or open TRANSMIT to send.")
                .font(metrics.font(11))
                .foregroundStyle(LCARSColors.peach)
            Text("Demo traffic is loaded until a live station is engaged.")
                .font(metrics.font(10))
                .foregroundStyle(LCARS.dim)
            Spacer()
        }
        .padding(.top, metrics.scaled(12))
    }

    private func byteLabel(_ size: Int) -> String {
        if size < 1024 { return "\(size) B" }
        if size < 1_048_576 { return String(format: "%.1f KB", Double(size) / 1024) }
        return String(format: "%.1f MB", Double(size) / 1_048_576)
    }
}

struct MailHTMLView: NSViewRepresentable {
    let html: String
    let allowRemote: Bool

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        config.preferences.isElementFullscreenEnabled = false
        let view = WKWebView(frame: .zero, configuration: config)
        view.setValue(false, forKey: "drawsBackground")
        view.navigationDelegate = context.coordinator
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        context.coordinator.allowRemote = allowRemote
        let wrapped = wrapHTML(html, allowRemote: allowRemote)
        if context.coordinator.lastHTML != wrapped {
            context.coordinator.lastHTML = wrapped
            view.loadHTMLString(wrapped, baseURL: nil)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var allowRemote = false
        var lastHTML = ""

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            if navigationAction.navigationType == .other {
                decisionHandler(.allow)
                return
            }
            if let url = navigationAction.request.url {
                NSWorkspace.shared.open(url)
            }
            decisionHandler(.cancel)
        }
    }

    private func wrapHTML(_ html: String, allowRemote: Bool) -> String {
        var body = html
        if !allowRemote {
            body = body.replacingOccurrences(
                of: "(?i)<img[^>]*>",
                with: "<span style=\"color:#996633\">[VISUAL HELD]</span>",
                options: .regularExpression
            )
        }
        return """
        <html><head><meta charset="utf-8">
        <style>
        html, body { background:#05060a; color:#ffcc66; font: 14px/1.45 -apple-system, sans-serif; margin:12px; }
        a { color:#66ccff; }
        </style></head><body>\(body)</body></html>
        """
    }
}
