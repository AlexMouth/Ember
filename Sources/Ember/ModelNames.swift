import Foundation

/// Short name of a model for the screen: "claude-opus-5-6" is "Opus 5.6", "gpt-5.6-terra" is "GPT-5.6 Terra".
/// Exports and price settings keep the exact id. A name it does not recognise is left as it is.
func modelName(_ id: String) -> String {
    var s = id.split(separator: "/").last.map(String.init) ?? id
    // A release date at the end says nothing to the reader.
    s = s.replacingOccurrences(of: #"[-@]20\d{6}$|-20\d{2}-\d{2}-\d{2}$|-latest$"#, with: "", options: .regularExpression)
    let lower = s.lowercased()
    let words = lower.split(separator: "-").map(String.init)
    guard words.count > 1, let vendor = words.first else { return id }
    switch vendor {
    case "claude":
        // The version comes after the family, or before it in old names (claude-3-5-sonnet).
        guard let family = words.first(where: { ["opus", "sonnet", "haiku", "fable"].contains($0) }) else { return id }
        let rest = words.dropFirst().filter { $0 != family }
        let version = rest.filter { Double($0) != nil }.joined(separator: ".")
        let extra = rest.filter { Double($0) == nil }.map(\.capitalized)
        return ([family.capitalized, version] + extra).filter { !$0.isEmpty }.joined(separator: " ")
    case "gpt":
        return (["GPT-" + words[1]] + words.dropFirst(2).map(\.capitalized)).joined(separator: " ")
    case "gemini":
        return words.map(\.capitalized).joined(separator: " ")
    case "mistral", "devstral", "ministral", "codestral", "magistral":
        // "mistral-5-0-nano" and "mistral-5-nano" are the same model.
        return MistralID.short(words.joined(separator: "-")).split(separator: "-").map(\.capitalized).joined(separator: " ")
            .replacingOccurrences(of: #"(?<= \d) (?=\d( |$))"#, with: ".", options: .regularExpression)
    default:
        return id
    }
}

/// Vibe writes "mistral-5-0-nano" where Mistral's price list says "mistral-5-nano".
enum MistralID {
    static func short(_ id: String) -> String {
        id.replacingOccurrences(of: #"(mistral-\d+)-0(?=-|$)"#, with: "$1", options: .regularExpression)
    }
}
