import AppKit
import PDFKit
import SwiftUI
import LCARSControls
import WebKit

struct PlainTextPreview: View {
    let text: String
    let metrics: LCARSMetrics

    var body: some View {
        ScrollView {
            Text(text)
                .font(metrics.monoFont(9))
                .foregroundStyle(LCARSColors.blue)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(metrics.scaled(10))
                .textSelection(.enabled)
        }
    }
}

struct RichTextPreview: NSViewRepresentable {
    let attributedText: NSAttributedString

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false

        let textView = NSTextView()
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 10, height: 10)
        textView.textStorage?.setAttributedString(attributedText)

        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView else { return }
        if textView.attributedString() != attributedText {
            textView.textStorage?.setAttributedString(attributedText)
        }
    }
}

struct HTMLPreview: NSViewRepresentable {
    let fileURL: URL

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.preferences.setValue(true, forKey: "allowFileAccessFromFileURLs")
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true

        let readabilityScript = """
        (function() {
            var doc = document.documentElement;
            if (!doc) { return; }

            var meta = document.querySelector('meta[name="color-scheme"]');
            if (!meta) {
                meta = document.createElement('meta');
                meta.name = 'color-scheme';
                document.head ? document.head.appendChild(meta) : doc.appendChild(meta);
            }
            meta.content = 'light';

            if (document.getElementById('lcars-html-preview-base')) { return; }

            var style = document.createElement('style');
            style.id = 'lcars-html-preview-base';
            style.textContent = [
                'html { color-scheme: light only; background: #ffffff; }',
                'body { background-color: #ffffff; color: #1a1a1a; }',
                'a { color: #0b57d0; }',
                'img, video, svg, table { max-width: 100%; height: auto; }',
                'pre, code { white-space: pre-wrap; word-break: break-word; }',
                '@media (prefers-color-scheme: dark) {',
                '  html { color-scheme: light only !important; background: #ffffff !important; }',
                '  body { background-color: #ffffff !important; color: #1a1a1a !important; }',
                '}'
            ].join('\\n');
            (document.head || doc).appendChild(style);
        })();
        """
        let userScript = WKUserScript(
            source: readabilityScript,
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: true
        )
        configuration.userContentController.addUserScript(userScript)

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.setValue(false, forKey: "drawsTransparentBackground")
        webView.underPageBackgroundColor = .white
        webView.appearance = NSAppearance(named: .aqua)

        context.coordinator.load(fileURL: fileURL, into: webView)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.load(fileURL: fileURL, into: webView)
    }

    final class Coordinator {
        private var loadedURL: URL?

        func load(fileURL: URL, into webView: WKWebView) {
            let target = fileURL.standardizedFileURL
            guard loadedURL != target else { return }
            loadedURL = target

            let readAccess = Self.readAccessDirectory(for: target)
            webView.loadFileURL(target, allowingReadAccessTo: readAccess)
        }

        private static func readAccessDirectory(for fileURL: URL) -> URL {
            let parent = fileURL.deletingLastPathComponent().standardizedFileURL
            let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL

            if parent.path.hasPrefix(home.path) {
                return home
            }

            if parent.path.hasPrefix("/Volumes/"), parent.pathComponents.count >= 3 {
                return URL(fileURLWithPath: "/\(parent.pathComponents[1])/\(parent.pathComponents[2])", isDirectory: true)
            }

            return parent
        }
    }
}

struct PDFPreview: NSViewRepresentable {
    let fileURL: URL

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.backgroundColor = .clear
        view.document = PDFDocument(url: fileURL)
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {
        let target = fileURL.standardizedFileURL
        if view.document?.documentURL?.standardizedFileURL != target {
            view.document = PDFDocument(url: target)
        }
    }
}

struct DocumentPreviewPanel: View {
    @EnvironmentObject private var browser: FileBrowserModel
    @EnvironmentObject private var preview: PreviewContentCoordinator
    @EnvironmentObject private var navigation: NavigationAndSectorTabCoordinator
    @Environment(\.lcarsMetrics) private var metrics

    var body: some View {
        Group {
            switch preview.previewDocumentKind {
            case .richText:
                if let attributed = preview.previewAttributedText {
                    RichTextPreview(attributedText: attributed)
                        .id(preview.previewDocumentURL)
                } else {
                    previewUnavailable("RICH TEXT UNAVAILABLE")
                }
            case .html:
                if let url = preview.previewDocumentURL {
                    HTMLPreview(fileURL: url)
                        .id(url)
                } else {
                    previewUnavailable("HTML UNAVAILABLE")
                }
            case .pdf:
                if let url = preview.previewDocumentURL {
                    PDFPreview(fileURL: url)
                        .id(url)
                } else {
                    previewUnavailable("PDF UNAVAILABLE")
                }
            case .plainText, .none:
                PlainTextPreview(text: preview.previewContent, metrics: metrics)
                    .id(navigation.selectedEntry(for: navigation.activePane)?.url)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func previewUnavailable(_ message: String) -> some View {
        Text(message)
            .font(metrics.font(10, weight: .bold))
            .foregroundStyle(LCARS.dim)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}