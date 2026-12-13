import LCARSShellSupport
import AppKit
import SwiftTerm
import SwiftUI

// MARK: - Coordinator / delegate

final class TerminalHostCoordinator: NSObject, LocalProcessTerminalViewDelegate {
    var tabID: UUID
    var isRunning = false
    var restartToken = 0
    /// When true, the next processTerminated is from an intentional restart/teardown.
    var ignoreNextTermination = false
    var onProcessExited: ((UUID) -> Void)?
    var onTitleChange: ((UUID, String) -> Void)?
    var onDirectoryChange: ((UUID, String) -> Void)?
    private var startupWorkItem: DispatchWorkItem?
    /// Last font size applied — avoids redundant SwiftTerm font resets every frame.
    var appliedFontSize: CGFloat = 0

    init(tabID: UUID, onProcessExited: ((UUID) -> Void)?) {
        self.tabID = tabID
        self.onProcessExited = onProcessExited
    }

    func attach(to view: LocalProcessTerminalView) {
        view.processDelegate = self
    }

    func cancelStartup() {
        startupWorkItem?.cancel()
        startupWorkItem = nil
    }

    func scheduleStartupCommand(_ command: String, on view: LocalProcessTerminalView) {
        cancelStartup()
        guard !command.isEmpty else { return }
        let work = DispatchWorkItem { [weak view] in
            guard let view, view.process.running else { return }
            view.process.send(data: ArraySlice(Array(command.utf8)))
        }
        startupWorkItem = work
        // Slight delay so login shells finish printing prompts before the command lands.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}

    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {
        let id = tabID
        let cleaned = title
        DispatchQueue.main.async { [weak self] in
            self?.onTitleChange?(id, cleaned)
        }
    }

    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {
        guard let directory, !directory.isEmpty else { return }
        let id = tabID
        DispatchQueue.main.async { [weak self] in
            self?.onDirectoryChange?(id, directory)
        }
    }

    func processTerminated(source: TerminalView, exitCode: Int32?) {
        isRunning = false
        cancelStartup()
        if ignoreNextTermination {
            ignoreNextTermination = false
            return
        }
        let id = tabID
        DispatchQueue.main.async { [weak self] in
            self?.onProcessExited?(id)
        }
    }
}

// MARK: - Appearance

enum TerminalAppearance {
    static func apply(to view: LocalProcessTerminalView, fontSize: CGFloat, force: Bool = false, coordinator: TerminalHostCoordinator? = nil) {
        if !force, let coordinator, abs(coordinator.appliedFontSize - fontSize) < 0.01 {
            return
        }
        view.nativeBackgroundColor = NSColor(red: 0.04, green: 0.04, blue: 0.04, alpha: 1)
        view.nativeForegroundColor = NSColor(red: 1.0, green: 0.8, blue: 0.4, alpha: 1)
        view.caretColor = NSColor(red: 1.0, green: 0.6, blue: 0.0, alpha: 1)
        view.selectedTextBackgroundColor = NSColor(red: 1.0, green: 0.6, blue: 0.0, alpha: 0.35)
        view.font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        coordinator?.appliedFontSize = fontSize
    }
}

// MARK: - Session launch

enum TerminalSession {
    static func start(
        in view: LocalProcessTerminalView,
        launch: ProfileLaunchConfig,
        directory: URL,
        coordinator: TerminalHostCoordinator
    ) {
        coordinator.cancelStartup()

        // Ensure prior process is fully marked stopped before re-launch.
        if view.process.running {
            coordinator.ignoreNextTermination = true
            view.terminate()
        }

        let shell = resolvedExecutable(launch.shellPath)
        let path = directory.standardizedFileURL.path
        view.startProcess(
            executable: shell,
            args: ShellLaunch.arguments(for: shell, login: launch.loginShell),
            environment: shellEnvironment(extra: launch.environment, profileName: launch.profileName),
            currentDirectory: path
        )
        coordinator.isRunning = true
        coordinator.scheduleStartupCommand(launch.startupCommand, on: view)
    }

    /// Prefer the profile shell if it exists; otherwise fall back to $SHELL / zsh / bash.
    static func resolvedExecutable(_ preferred: String) -> String {
        let trimmed = preferred.trimmingCharacters(in: .whitespacesAndNewlines)
        let expanded = expandTilde(trimmed)
        if !expanded.isEmpty, FileManager.default.isExecutableFile(atPath: expanded) {
            return expanded
        }
        if let shell = ProcessInfo.processInfo.environment["SHELL"],
           FileManager.default.isExecutableFile(atPath: shell) {
            return shell
        }
        for candidate in ["/bin/zsh", "/bin/bash", "/bin/sh"] {
            if FileManager.default.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return "/bin/zsh"
    }

    private static func expandTilde(_ path: String) -> String {
        if path == "~" {
            return NSHomeDirectory()
        }
        if path.hasPrefix("~/") {
            return NSHomeDirectory() + String(path.dropFirst(1))
        }
        return path
    }

    private static func shellEnvironment(extra: [String: String], profileName: String) -> [String] {
        let parent = ProcessInfo.processInfo.environment
        var vars = ShellLaunch.baseEnvironment(path: sanitizeEnvValue(ShellLaunch.path(from: parent)))
        upsert(&vars, key: "LCARS_TERMINAL", value: "1")
        upsert(&vars, key: "LCARS_PROFILE", value: sanitizeEnvValue(profileName))
        upsert(&vars, key: "COLORTERM", value: "truecolor")
        upsert(&vars, key: "TERM_PROGRAM", value: "LCARSTerminal")

        ShellLaunch.appendInheritedVariables(
            to: &vars,
            from: parent,
            additionalKeys: ["LANG", "LC_ALL", "LC_CTYPE", "EDITOR", "VISUAL", "HOME", "USER", "LOGNAME", "TMPDIR"]
        )

        for (key, value) in extra {
            let cleanKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanKey.isEmpty, !cleanKey.contains("=") else { continue }
            upsert(&vars, key: cleanKey, value: value)
        }

        return vars
    }

    private static func sanitizeEnvValue(_ value: String) -> String {
        // Avoid newlines breaking the KEY=value environment array format.
        value
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
    }

    private static func upsert(_ vars: inout [String], key: String, value: String) {
        vars.removeAll { $0.hasPrefix("\(key)=") }
        vars.append("\(key)=\(sanitizeEnvValue(value))")
    }

    static func sendClear(to view: LocalProcessTerminalView) {
        guard view.process.running else { return }
        // Prefer ANSI clear + scrollback-friendly form when available via shell.
        let command = "clear\n"
        view.process.send(data: ArraySlice(Array(command.utf8)))
    }
}

// MARK: - Clear command bridge

@MainActor
final class TerminalCommandBridge: ObservableObject {
    weak var activeView: LocalProcessTerminalView?

    func clear() {
        guard let view = activeView else { return }
        TerminalSession.sendClear(to: view)
    }

    func sendText(_ text: String) {
        guard let view = activeView, view.process.running else { return }
        view.process.send(data: ArraySlice(Array(text.utf8)))
    }
}

// MARK: - SwiftUI host

struct TerminalHostContainer: View {
    let tab: TerminalTab
    let isActive: Bool
    /// When false, do not steal key focus (e.g. while a sheet is open).
    let allowFocus: Bool
    let bridge: TerminalCommandBridge
    let onProcessExited: (UUID) -> Void
    let onTitleChange: (UUID, String) -> Void
    let onDirectoryChange: (UUID, String) -> Void

    var body: some View {
        TerminalHostViewRepresentable(
            tab: tab,
            isActive: isActive,
            allowFocus: allowFocus,
            bridge: bridge,
            onProcessExited: onProcessExited,
            onTitleChange: onTitleChange,
            onDirectoryChange: onDirectoryChange
        )
    }
}

private struct TerminalHostViewRepresentable: NSViewRepresentable {
    let tab: TerminalTab
    let isActive: Bool
    let allowFocus: Bool
    let bridge: TerminalCommandBridge
    let onProcessExited: (UUID) -> Void
    let onTitleChange: (UUID, String) -> Void
    let onDirectoryChange: (UUID, String) -> Void

    func makeCoordinator() -> TerminalHostCoordinator {
        let coordinator = TerminalHostCoordinator(tabID: tab.id, onProcessExited: onProcessExited)
        coordinator.onTitleChange = onTitleChange
        coordinator.onDirectoryChange = onDirectoryChange
        return coordinator
    }

    func makeNSView(context: Context) -> LocalProcessTerminalView {
        let view = LocalProcessTerminalView(frame: .zero)
        TerminalAppearance.apply(
            to: view,
            fontSize: tab.effectiveFontSize,
            force: true,
            coordinator: context.coordinator
        )
        context.coordinator.attach(to: view)
        context.coordinator.restartToken = tab.restartToken
        context.coordinator.tabID = tab.id
        TerminalSession.start(
            in: view,
            launch: tab.launch,
            directory: tab.workingDirectory,
            coordinator: context.coordinator
        )
        if isActive {
            bridge.activeView = view
        }
        return view
    }

    func updateNSView(_ nsView: LocalProcessTerminalView, context: Context) {
        context.coordinator.tabID = tab.id
        context.coordinator.onProcessExited = onProcessExited
        context.coordinator.onTitleChange = onTitleChange
        context.coordinator.onDirectoryChange = onDirectoryChange

        TerminalAppearance.apply(
            to: nsView,
            fontSize: tab.effectiveFontSize,
            coordinator: context.coordinator
        )

        if context.coordinator.restartToken != tab.restartToken {
            context.coordinator.restartToken = tab.restartToken
            context.coordinator.isRunning = false
            TerminalSession.start(
                in: nsView,
                launch: tab.launch,
                directory: tab.workingDirectory,
                coordinator: context.coordinator
            )
        }

        if isActive {
            bridge.activeView = nsView
            // Only claim first responder when allowed and we aren't already first responder.
            // Avoids stealing focus every second when chronometer updates re-render the tree.
            if allowFocus,
               nsView.window?.firstResponder !== nsView {
                DispatchQueue.main.async {
                    guard allowFocus else { return }
                    nsView.window?.makeFirstResponder(nsView)
                }
            }
        }
    }

    static func dismantleNSView(_ nsView: LocalProcessTerminalView, coordinator: TerminalHostCoordinator) {
        coordinator.cancelStartup()
        coordinator.ignoreNextTermination = true
        nsView.terminate()
        coordinator.isRunning = false
    }
}
