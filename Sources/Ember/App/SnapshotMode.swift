import Foundation

/// `--snapshot` only draws pictures: no ScrollView (ImageRenderer cannot draw them), and prices are
/// neither downloaded nor saved.
enum SnapshotMode {
    static let on = CommandLine.arguments.contains("--snapshot")
    /// Draws the plain surfaces of « Réduire la transparence »; the Mac's own setting is not read, for the same pictures everywhere.
    static let plain = CommandLine.arguments.contains("--plain")
    static func reduced(_ setting: Bool) -> Bool { on ? plain : setting }
    /// `--only window-,popover` draws just the pictures whose name starts with one of these.
    static let only: [String] = CommandLine.arguments.firstIndex(of: "--only").flatMap { $0 + 1 < CommandLine.arguments.count ? CommandLine.arguments[$0 + 1] : nil }
        .map { $0.split(separator: ",").map(String.init) } ?? []
    static func wants(_ name: String) -> Bool { only.isEmpty || only.contains { name.hasPrefix($0) } }
}
