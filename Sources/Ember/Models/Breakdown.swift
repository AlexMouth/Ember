import Foundation

/// The total of one project, model or AI.
struct Breakdown: Hashable {
    /// What its records share: the model, or the key of the project.
    var key: String
    var name: String
    var cost: Double = 0
    var tokens: Int = 0
}
