import CryptoKit
import Foundation
import SQLite3
import Testing

@testable import Ember

// MARK: - Helpers

func tempDir() throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ember-test-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

func lines(_ s: String) -> [Substring] { s.split(separator: "\n") }
