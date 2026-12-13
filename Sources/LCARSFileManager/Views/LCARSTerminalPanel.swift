import LCARSShellSupport
import AppKit
import SwiftTerm
import SwiftUI
import LCARSControls

// MARK: - Terminal host (SwiftTerm)

struct LCARSTerminalHostView: NSViewRepresentable {
    let workingDirectory: URL
    let isActive: Bool
    let syncToken: Int

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> LocalProcessTerminalView {
        let view = LocalProcessTerminalView(frame: .zero)
        LCARSTerminalAppearance.apply(to: view)
        if isActive {
            LCARSTerminalSession.start(in: view, directory: workingDirectory, coordinator: context.coordinator)
        }
        return view
    }

    func updateNSView(_ nsView: LocalProcessTerminalView, context: Context) {
        guard isActive else {
            if context.coordinator.isRunning {
                nsView.terminate()
                context.coordinator.isRunning = false
            }
            return
        }

        if !context.coordinator.isRunning {
            LCARSTerminalSession.start(in: nsView, directory: workingDirectory, coordinator: context.coordinator)
        }

        let path = workingDirectory.standardizedFileURL.path
        if context.coordinator.lastDirectoryPath != path || context.coordinator.lastSyncToken != syncToken {
            LCARSTerminalSession.changeDirectory(in: nsView, to: workingDirectory)
            context.coordinator.lastDirectoryPath = path
            context.coordinator.lastSyncToken = syncToken
        }

        DispatchQueue.main.async {
            nsView.window?.makeFirstResponder(nsView)
        }
    }

    static func dismantleNSView(_ nsView: LocalProcessTerminalView, coordinator: Coordinator) {
        nsView.terminate()
        coordinator.isRunning = false
    }

    final class Coordinator {
        var isRunning = false
        var lastDirectoryPath: String?
        var lastSyncToken = 0
    }
}

private enum LCARSTerminalAppearance {
    static func apply(to view: LocalProcessTerminalView) {
        view.nativeBackgroundColor = NSColor(red: 0.04, green: 0.04, blue: 0.04, alpha: 1)
        view.nativeForegroundColor = NSColor(red: 1.0, green: 0.8, blue: 0.4, alpha: 1)
        view.caretColor = NSColor(red: 1.0, green: 0.6, blue: 0.0, alpha: 1)
        view.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
    }
}

private enum LCARSTerminalSession {
    static func start(
        in view: LocalProcessTerminalView,
        directory: URL,
        coordinator: LCARSTerminalHostView.Coordinator
    ) {
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        let path = directory.standardizedFileURL.path
        view.startProcess(
            executable: shell,
            args: ShellLaunch.arguments(for: shell, login: true),
            environment: shellEnvironment(),
            currentDirectory: path
        )
        coordinator.isRunning = true
        coordinator.lastDirectoryPath = path
    }

    private static func shellEnvironment() -> [String] {
        let parent = ProcessInfo.processInfo.environment
        var variables = ShellLaunch.baseEnvironment(path: ShellLaunch.path(from: parent))
        ShellLaunch.appendInheritedVariables(to: &variables, from: parent)
        return variables
    }

    static func changeDirectory(in view: LocalProcessTerminalView, to directory: URL) {
        guard view.process.running else { return }
        let path = directory.standardizedFileURL.path.replacingOccurrences(of: "'", with: "'\\''")
        let command = "cd '\(path)'\n"
        let bytes = Array(command.utf8)
        view.process.send(data: ArraySlice(bytes))
    }
}

// MARK: - LCARS panel chrome

struct LCARSTerminalPanel: View {
    @EnvironmentObject private var browser: FileBrowserModel
    @EnvironmentObject private var navigation: NavigationAndSectorTabCoordinator
    @Environment(\.lcarsMetrics) private var metrics

    var body: some View {
        VStack(spacing: 0) {
            header
            LCARSTerminalHostView(
                workingDirectory: navigation.currentURL,
                isActive: browser.showingTerminal,
                syncToken: browser.terminalSyncToken
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(metrics.scaled(6))
        }
        .frame(height: metrics.terminalHeight)
        .background(LCARS.panel)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(LCARSColors.orange)
                .frame(height: 2)
        }
    }

    private var header: some View {
        HStack(spacing: metrics.scaled(8)) {
            Text("TERMINAL")
                .font(metrics.font(10, weight: .bold))
                .tracking(1.1)
                .foregroundStyle(.black)

            Text(browser.terminalPathLabel)
                .font(metrics.monoFont(8.5))
                .foregroundStyle(.black.opacity(0.75))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button("SYNC") { browser.syncTerminalDirectory() }
                .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.cyan))

            Button("CLOSE") { browser.closeTerminal() }
                .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.orange))
        }
        .padding(.horizontal, metrics.scaled(10))
        .padding(.vertical, metrics.scaled(5))
        .background(LCARSColors.orange)
    }
}