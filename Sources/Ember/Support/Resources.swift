import Foundation

extension Bundle {
    /// Ember's prices and rules. `Bundle.module` is not enough: depending on the version of Swift, it only looks
    /// next to `Contents` and in the build folder, so an app copied to another Mac would stop at launch.
    static let ember: Bundle = Bundle.main.url(forResource: "Ember_Ember", withExtension: "bundle")
        .flatMap { Bundle(url: $0) } ?? .module
}
