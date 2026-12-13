import Foundation
import WebKit

private final class JavaScriptWaiter<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var finished = false

    func finish(_ value: T?, continuation: CheckedContinuation<T?, Never>) {
        lock.lock()
        defer { lock.unlock() }
        guard !finished else { return }
        finished = true
        continuation.resume(returning: value)
    }
}

@MainActor
final class WebKitVideoPlayerController: NSObject {
    let webView: WKWebView

    private var sourceURL: URL?
    private var navigationFinished = false
    private var navigationFailed = false
    private var usesAudioElement = false

    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.allowsAirPlayForMediaPlayback = true

        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        webView.setValue(false, forKey: "drawsBackground")
        webView.navigationDelegate = self
    }

    func load(mediaURL: URL, audioOnly: Bool = false, subtitleURL: URL? = nil, subtitleLanguage: String = "en", timeout: TimeInterval) async -> Bool {
        guard !mediaURL.isFileURL else { return false }

        sourceURL = mediaURL
        navigationFinished = false
        navigationFailed = false
        usesAudioElement = audioOnly

        func escape(_ url: URL) -> String {
            url.absoluteString
                .replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "\"", with: "&quot;")
                .replacingOccurrences(of: "'", with: "&#39;")
        }

        let escaped = escape(mediaURL)
        let element = audioOnly ? "audio" : "video"
        let hasSubtitleTrack = !audioOnly && subtitleURL != nil

        // WebVTT sidecar subtitles render natively via a <track> element. The default
        // attribute plus forcing mode='showing' below makes the captions visible on load.
        var trackTag = ""
        if hasSubtitleTrack, let subtitleURL {
            let escapedSub = escape(subtitleURL)
            let lang = subtitleLanguage.isEmpty ? "en" : subtitleLanguage
            trackTag = "<track id=\"subs\" kind=\"subtitles\" src=\"\(escapedSub)\" srclang=\"\(lang)\" label=\"\(lang.uppercased())\" default>"
        }

        // crossorigin is only required when loading external <track> files; omitting it
        // for plain playback avoids unnecessary CORS failures on the local HTTP server.
        let crossOriginAttr = hasSubtitleTrack ? " crossorigin=\"anonymous\"" : ""

        let html = """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        <style>
          html, body { margin: 0; height: 100%; background: #000; overflow: hidden; }
          \(element) { width: 100%; height: 100%; object-fit: contain; background: #000; }
          ::cue { font-size: 1.05em; }
        </style>
        </head>
        <body>
        <\(element) id="player" playsinline preload="auto"\(crossOriginAttr) src="\(escaped)">\(trackTag)</\(element)>
        <script>
          (function() {
            var p = document.getElementById('player');
            if (p && p.textTracks && p.textTracks.length > 0) {
              p.textTracks[0].mode = 'showing';
              p.addEventListener('loadedmetadata', function() {
                if (p.textTracks.length > 0) { p.textTracks[0].mode = 'showing'; }
              });
            }
          })();
        </script>
        </body>
        </html>
        """

        webView.loadHTMLString(html, baseURL: mediaURL.deletingLastPathComponent())
        return await waitForNavigationAndMetadata(timeout: timeout)
    }

    func play() {
        evaluate(
            """
            (function() {
              const player = document.getElementById('player');
              if (!player) { return false; }
              player.muted = true;
              const promise = player.play();
              if (promise && promise.then) {
                promise.then(function() { player.muted = false; }).catch(function() {});
              } else {
                player.muted = false;
              }
              return true;
            })();
            """
        )
    }

    func pause() {
        evaluate(
            """
            (function() {
              const player = document.getElementById('player');
              if (player) { player.pause(); }
            })();
            """
        )
    }

    func stop() {
        evaluate(
            """
            (function() {
              const player = document.getElementById('player');
              if (player) {
                player.pause();
                player.currentTime = 0;
              }
            })();
            """
        )
    }

    func cleanup() {
        stop()
        sourceURL = nil
        navigationFinished = false
        navigationFailed = false
        webView.stopLoading()
        webView.loadHTMLString("", baseURL: nil)
        webView.removeFromSuperview()
    }

    func seek(to time: TimeInterval) {
        let clamped = max(0, time)
        evaluate(
            """
            (function() {
              const player = document.getElementById('player');
              if (player) { player.currentTime = \(clamped); }
            })();
            """
        )
    }

    var currentTime: TimeInterval {
        get async {
            await readNumber(playerScript("currentTime")) ?? 0
        }
    }

    var duration: TimeInterval {
        get async {
            await readNumber(playerScript("duration")) ?? 0
        }
    }

    var isPlaying: Bool {
        get async {
            await readBoolean(
                """
                (function() {
                  const player = document.getElementById('player');
                  if (!player) { return false; }
                  return !player.paused;
                })();
                """
            ) ?? false
        }
    }

    var hasPlaybackError: Bool {
        get async { await playbackHasError }
    }

    func readyState() async -> Int {
        let value = await readNumber(playerScript("readyState")) ?? 0
        return max(0, Int(value.rounded(.down)))
    }

    func hasDecodedFrames() async -> Bool {
        await readBoolean(
            """
            (function() {
              const player = document.getElementById('player');
              if (!player || player.error) { return false; }
              return player.readyState >= 2 && (player.currentTime > 0 || player.videoWidth > 0 || player.duration > 0);
            })();
            """
        ) ?? false
    }

    private func playerScript(_ property: String) -> String {
        """
        (function() {
          const player = document.getElementById('player');
          if (!player) { return 0; }
          const value = player.\(property);
          return Number.isFinite(value) ? value : 0;
        })();
        """
    }

    private func waitForNavigationAndMetadata(timeout: TimeInterval) async -> Bool {
        let deadline = Date().addingTimeInterval(max(timeout, 0.1))
        while Date() < deadline {
            if navigationFailed { return false }
            if navigationFinished, await hasReadableMetadata() {
                return true
            }
            if await playbackHasError {
                return false
            }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        let hasError = await playbackHasError
        if navigationFailed || hasError { return false }
        let readable = await hasReadableMetadata()
        return navigationFinished && readable
    }

    private func hasReadableMetadata() async -> Bool {
        await readBoolean(
            """
            (function() {
              const player = document.getElementById('player');
              if (!player || player.error) { return false; }
              return player.readyState >= 1;
            })();
            """
        ) ?? false
    }

    private var playbackHasError: Bool {
        get async {
            await readBoolean(
                """
                (function() {
                  const player = document.getElementById('player');
                  if (!player) { return false; }
                  return !!player.error;
                })();
                """
            ) ?? false
        }
    }

    private func evaluate(_ script: String) {
        webView.evaluateJavaScript(script, completionHandler: nil)
    }

    private func readBoolean(_ script: String, timeout: TimeInterval = 2) async -> Bool? {
        await readJavaScriptValue(script, timeout: timeout) { value in
            if let number = value as? NSNumber { return number.boolValue }
            if let boolean = value as? Bool { return boolean }
            return nil
        }
    }

    private func readNumber(_ script: String, timeout: TimeInterval = 2) async -> Double? {
        await readJavaScriptValue(script, timeout: timeout) { value in
            if let number = value as? NSNumber { return number.doubleValue }
            if let double = value as? Double { return double }
            if let int = value as? Int { return Double(int) }
            return nil
        }
    }

    private func readJavaScriptValue<T>(
        _ script: String,
        timeout: TimeInterval,
        map: @escaping @MainActor (Any?) -> T?
    ) async -> T? {
        await withCheckedContinuation { continuation in
            let waiter = JavaScriptWaiter<T>()

            webView.evaluateJavaScript(script) { value, _ in
                Task { @MainActor in
                    waiter.finish(map(value), continuation: continuation)
                }
            }

            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(max(timeout, 0.1) * 1_000_000_000))
                waiter.finish(nil, continuation: continuation)
            }
        }
    }
}

extension WebKitVideoPlayerController: WKNavigationDelegate {
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        navigationFinished = true
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        navigationFailed = true
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        navigationFailed = true
    }
}