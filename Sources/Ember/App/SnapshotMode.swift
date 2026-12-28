import Foundation

/// `--snapshot` only draws pictures: no ScrollView (ImageRenderer cannot draw them), and prices are
/// neither downloaded nor saved.
enum SnapshotMode {
    static let on = CommandLine.arguments.contains("--snapshot")
}
