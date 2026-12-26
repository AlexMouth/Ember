import Foundation

/// `--snapshot` only draws pictures: no ScrollView (ImageRenderer cannot draw them), and prices are
/// neither downloaded nor saved.
enum SnapshotMode {
    static let on = CommandLine.arguments.contains("--snapshot")
    /// Window captures cannot draw glass, and its text comes out black: solid cards instead.
    @MainActor static var solidCards = false
}
