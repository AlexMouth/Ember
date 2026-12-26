import AppKit
import Foundation

/// Opens Terminal on Claude Code through a throwaway .command file (no Automation permission needed).
/// `/login` is for an account that is signed out or has no usable sign-in.
enum ClaudeLink {
    static let installPage = URL(string: tr("https://code.claude.com/docs/fr/setup", "https://code.claude.com/docs/en/setup"))!

    /// Uses the same `claude` as the readings: nvm and others only add theirs to the PATH of interactive shells.
    static func script(login: Bool, path: String?) -> String {
        var lines = ["#!/bin/zsh -l", "clear"]
        if let path { lines.append("export PATH=\(quoted((path as NSString).deletingLastPathComponent)):\"$PATH\"") }
        if login { lines.append("echo \"" + tr("Connexion de Claude Code…", "Signing in to Claude Code…") + "\"") }
        lines.append((path.map(quoted) ?? "claude") + (login ? " /login" : ""))
        return lines.joined(separator: "\n") + "\n"
    }

    /// `s` as a single word for the shell, whatever it contains.
    static func quoted(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    static func open(login: Bool) {
        let f = FileManager.default.temporaryDirectory.appendingPathComponent("ember-claude.command")
        try? script(login: login, path: ClaudeCLI.locate()).write(to: f, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: f.path)
        NSWorkspace.shared.open(f)
    }
}

extension LiveError.Kind {
    /// What the user can do about the problem.
    var fixTitle: String {
        switch self {
        case .notInstalled: tr("Installer Claude Code", "Install Claude Code")
        case .unavailable: tr("Se connecter", "Sign in")
        case .failed: tr("Ouvrir Claude Code", "Open Claude Code")
        }
    }

    func fix() {
        switch self {
        case .notInstalled: NSWorkspace.shared.open(ClaudeLink.installPage)
        case .unavailable: ClaudeLink.open(login: true)
        case .failed: ClaudeLink.open(login: false)
        }
    }
}
