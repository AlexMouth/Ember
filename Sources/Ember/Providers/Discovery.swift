import Foundation

/// Providers are re-evaluated on every refresh: the readers Ember knows, a catalog of
/// well-known AI tools, and anything on disk whose name looks like an AI tool.
/// A new agent installed (or first used) therefore shows up without touching Ember.
enum Discovery {
    /// (id, display name, SF symbol, probes)
    /// Where command-line tools get installed (Homebrew, npm, pip, cargo, bun…).
    static var binDirs: [String] {
        var dirs = ["/opt/homebrew/bin", "/usr/local/bin", "~/.local/bin", "~/.npm-global/bin", "~/.bun/bin",
                    "~/.cargo/bin", "~/.volta/bin", "~/Library/pnpm", "~/.deno/bin", "~/.opencode/bin"]
        let nvm = expand("~/.nvm/versions/node")
        for v in (try? FileManager.default.contentsOfDirectory(atPath: nvm)) ?? [] { dirs.append(nvm + "/" + v + "/bin") }
        return dirs
    }

    /// The places a command-line tool of one of these names would be.
    static func cli(_ names: String...) -> [String] { binDirs.flatMap { d in names.map { d + "/" + $0 } } }

    /// (id, display name, SF symbol, probes)
    static var catalog: [(String, String, String, [String])] { [
        ("copilot", "GitHub Copilot", "airplane", ["~/.copilot", "~/.config/github-copilot"] + cli("copilot")),
        ("chatgpt", "ChatGPT (app)", "bubble.left.and.bubble.right", ["/Applications/ChatGPT.app"]),
        ("claude-desktop", "Claude (app)", "text.bubble", ["/Applications/Claude.app"]),
        ("gemini-app", "Gemini (app)", "sparkles", ["/Applications/Gemini.app"]),
        ("kimi", "Kimi (app)", "moon.stars", ["/Applications/Kimi.app"] + cli("kimi")),
        ("ollama", "Ollama", "cpu", ["~/.ollama", "/Applications/Ollama.app"] + cli("ollama")),
        ("opencode", "OpenCode", "terminal", ["~/.local/share/opencode", "~/.config/opencode"] + cli("opencode")),
        ("aider", "Aider", "wrench", ["~/.aider.chat.history.md", "~/.aider"] + cli("aider")),
        ("windsurf", "Windsurf", "wind", ["/Applications/Windsurf.app", "~/.windsurf", "~/.codeium"]),
        ("zed", "Zed", "bolt", ["/Applications/Zed.app"]),
        ("antigravity", "Antigravity", "arrow.up.forward.circle", ["/Applications/Antigravity.app", "~/.antigravity"]),
        ("trae", "Trae", "t.circle", ["/Applications/Trae.app"]),
        ("lmstudio", "LM Studio", "cube", ["/Applications/LM Studio.app", "~/.lmstudio"] + cli("lms")),
        ("perplexity", "Perplexity", "magnifyingglass", ["/Applications/Perplexity.app"]),
        ("grok", "Grok", "xmark.circle", ["/Applications/Grok.app"] + cli("grok")),
        ("mistral", "Mistral / Vibe", "wind", ["~/.vibe", "/Applications/Le Chat.app"] + cli("vibe")),
        ("qwen", "Qwen Code", "q.circle", ["~/.qwen"] + cli("qwen")),
        ("goose", "Goose", "bird", ["~/.config/goose", "~/.local/share/goose", "/Applications/Goose.app"] + cli("goose")),
        ("amp", "Amp", "bolt.circle", ["~/.amp", "~/.config/amp"] + cli("amp")),
        ("droid", "Factory Droid", "gearshape.2", ["~/.factory"] + cli("droid")),
        ("cline", "Cline", "terminal.fill", ["~/.cline"] + cli("cline")),
        ("continue", "Continue", "arrow.right.circle", ["~/.continue"]),
        ("crush", "Crush", "sparkle", ["~/.config/crush", "~/.local/share/crush"] + cli("crush")),
        ("warp", "Warp", "terminal", ["/Applications/Warp.app"]),
        ("deepseek", "DeepSeek", "water.waves", ["/Applications/DeepSeek.app"]),
        ("junie", "Junie", "j.circle", ["~/.junie"] + cli("junie")),
        ("augment", "Augment", "plus.circle", ["~/.augment"] + cli("auggie")),
        ("kilo", "Kilo Code", "k.circle", ["~/.kilocode"] + cli("kilocode")),
        ("openhands", "OpenHands", "hand.raised", ["~/.openhands"] + cli("openhands")),
        ("codebuff", "Codebuff", "hammer", ["~/.config/manicode"] + cli("codebuff")),
        ("llamacpp", "llama.cpp", "hare", cli("llama-cli", "llama-server")),
        ("jan", "Jan", "circle.hexagongrid", ["/Applications/Jan.app"]),
        ("msty", "Msty", "m.circle", ["/Applications/Msty.app", "/Applications/Msty Studio.app"]),
        ("gpt4all", "GPT4All", "g.circle", ["/Applications/gpt4all", "/Applications/GPT4All.app"]),
        ("chatbox", "Chatbox", "text.bubble.fill", ["/Applications/Chatbox.app"]),
        ("cherry", "Cherry Studio", "leaf", ["/Applications/Cherry Studio.app"]),
        ("boltai", "BoltAI", "bolt.horizontal", ["/Applications/BoltAI.app"]),
        ("anythingllm", "AnythingLLM", "tray.full", ["/Applications/AnythingLLM.app"]),
        ("void", "Void", "circle.dashed", ["/Applications/Void.app"]),
        ("pieces", "Pieces", "puzzlepiece", ["/Applications/Pieces.app"]),
    ] }

    /// Name fragments that make an unknown app or dot-folder look like an AI tool.
    static let keywords = ["claude", "codex", "gpt", "gemini", "copilot", "llm", "openai", "anthropic", "deepseek",
                           "mistral", "grok", "qwen", "kimi", "perplexity", "cursor", "windsurf", "cline", "aider",
                           "ollama", "opencode", "kiro", "agent-cli", "-ai", "ai-"]
    static let ignore = ["ember", "claude code url handler", "chrome", "brave", "chromium", "comet"]

    private static let lock = NSLock()
    nonisolated(unsafe) private static var cached: (at: Date, list: [UsageProvider])?
    static let ttl: TimeInterval = 600

    /// Provider list, rebuilt at most every `ttl` seconds (scanning /Applications and the
    /// home folder on every refresh is wasted I/O). `force` bypasses the cache.
    static func providers(force: Bool = false) -> [UsageProvider] {
        lock.lock(); defer { lock.unlock() }
        if !force, let c = cached, Date().timeIntervalSince(c.at) < ttl { return c.list }
        let list = build()
        cached = (Date(), list)
        return list
    }

    /// The next reading looks for AIs again, instead of waiting for the cache to expire.
    static func invalidate() { lock.lock(); cached = nil; lock.unlock() }

    /// When the AIs were last looked for.
    static var lastSearch: Date? { lock.lock(); defer { lock.unlock() }; return cached?.at }

    static func build() -> [UsageProvider] {
        var list: [UsageProvider] = [ClaudeCode(), Codex(), GeminiCLI(), KiroCLI(), CursorIDE()]
        var known = Set(list.map { $0.id })
        var probed = Set<String>()  // lower-cased paths already covered
        for (id, name, sym, probes) in catalog {
            list.append(Detected(id: id, name: name, symbol: sym, probes: probes, reason: tr("Détecté automatiquement (aucun journal d'usage exploitable pour l'instant).", "Found automatically (no usable usage log yet).")))
            known.insert(id)
            probes.forEach { probed.insert(expand($0).lowercased()) }
        }
        // Anything else that looks like an AI tool.
        let fm = FileManager.default
        let home = NSHomeDirectory()
        var candidates: [(String, String)] = []  // (display name, path)
        for dir in ["/Applications", home + "/Applications"] {
            for n in (try? fm.contentsOfDirectory(atPath: dir)) ?? [] where n.hasSuffix(".app") {
                candidates.append((String(n.dropLast(4)), dir + "/" + n))
            }
        }
        for n in (try? fm.contentsOfDirectory(atPath: home)) ?? [] where n.hasPrefix(".") && n.count > 2 && !n.dropFirst().contains(".") {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: home + "/" + n, isDirectory: &isDir), isDir.boolValue else { continue }
            candidates.append((String(n.dropFirst()), home + "/" + n))
        }
        for (name, path) in candidates {
            let low = name.lowercased()
            guard keywords.contains(where: { low.contains($0) }), !ignore.contains(where: { low.contains($0) }),
                  !probed.contains(path.lowercased()) else { continue }
            let id = "auto-" + low.replacingOccurrences(of: " ", with: "-")
            if known.contains(id) || known.contains(low) { continue }
            // Skip tools Ember already reads natively.
            let bases = ["claude", "codex", "gemini", "kiro", "cursor", "chatgpt", "kimi", "ollama", "opencode", "aider"]
            if bases.contains(where: { low == $0 || low.hasPrefix($0 + " ") || low.hasPrefix($0 + "-") || low.hasPrefix($0 + "_") }) { continue }
            known.insert(id)
            list.append(Detected(id: id, name: name.prefix(1).uppercased() + name.dropFirst(), symbol: "sparkle.magnifyingglass",
                                 probes: [path], reason: tr("Nouvel agent détecté automatiquement.", "New agent found automatically.")))
        }
        return list
    }
}
