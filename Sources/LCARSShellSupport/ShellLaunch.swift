import Foundation
import SwiftTerm

public enum ShellLaunch {
    public static func arguments(for shell: String, login: Bool) -> [String] {
        let name = (shell as NSString).lastPathComponent.lowercased()
        if !login {
            switch name {
            case "zsh", "bash", "fish": return ["-i"]
            default: return []
            }
        }
        switch name {
        case "zsh": return ["-l", "-i"]
        case "bash": return ["--login", "-i"]
        case "fish": return ["-l"]
        default: return ["-l"]
        }
    }

    public static func baseEnvironment(path: String) -> [String] {
        var variables = Terminal.getEnvironmentVariables(termName: "xterm-256color", trueColor: true)
        variables.append("PATH=\(path)")
        return variables
    }

    public static func appendInheritedVariables(
        to variables: inout [String],
        from parent: [String: String],
        additionalKeys: [String] = []
    ) {
        let passthrough = [
            "HOMEBREW_PREFIX", "HOMEBREW_CELLAR", "HOMEBREW_REPOSITORY",
            "INFOPATH", "MANPATH", "SSH_AUTH_SOCK",
        ] + additionalKeys
        for key in passthrough where !variables.contains(where: { $0.hasPrefix("\(key)=") }) {
            if let value = parent[key], !value.isEmpty {
                variables.append("\(key)=\(value)")
            }
        }
    }

    public static func path(from parent: [String: String]) -> String {
        var components: [String] = []

        func appendUnique(_ path: String) {
            guard !path.isEmpty, !components.contains(path) else { return }
            components.append(path)
        }

        if let parentPath = parent["PATH"] {
            for entry in parentPath.split(separator: ":") {
                appendUnique(String(entry))
            }
        }

        let home = parent["HOME"] ?? NSHomeDirectory()
        let brewCandidates = [
            "/opt/homebrew/bin",
            "/opt/homebrew/sbin",
            "/usr/local/bin",
            "/usr/local/sbin",
            "\(home)/.local/bin",
        ]
        for candidate in brewCandidates where FileManager.default.fileExists(atPath: candidate) {
            appendUnique(candidate)
        }

        for fallback in ["/usr/bin", "/bin", "/usr/sbin", "/sbin"] {
            appendUnique(fallback)
        }

        return components.joined(separator: ":")
    }
}
