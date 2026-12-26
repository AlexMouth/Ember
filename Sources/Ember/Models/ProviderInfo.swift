import Foundation

enum ProviderStatus: Equatable {
    case active(records: Int)
    case detectedNoData(reason: String)
    case notInstalled
}

struct ProviderInfo: Identifiable, Equatable {
    var id: String
    var name: String
    var symbol: String
    var status: ProviderStatus
    var paths: [String]  // what the app reads, shown in the privacy pane
    var installed = true  // false: only the usage of its deleted logs is left
    var warning: String? = nil  // what the last scan could not read
}
