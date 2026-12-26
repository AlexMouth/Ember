import Foundation

extension Array {
    /// First index where `test` holds, in an array sorted for it.
    func partitioningIndex(_ test: (Element) -> Bool) -> Int {
        var lo = 0, hi = count
        while lo < hi { let mid = (lo + hi) / 2; if test(self[mid]) { hi = mid } else { lo = mid + 1 } }
        return lo
    }
}
