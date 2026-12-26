import Foundation

/// Results of a concurrent scan, one slot per provider, in provider order.
final class ScanSlots: @unchecked Sendable {
    private var slots: [ScanOutput?]
    private let lock = NSLock()
    init(count: Int) { slots = Array(repeating: nil, count: count) }
    func set(_ i: Int, _ o: ScanOutput) { lock.lock(); slots[i] = o; lock.unlock() }
    var values: [ScanOutput?] { lock.lock(); defer { lock.unlock() }; return slots }
}
