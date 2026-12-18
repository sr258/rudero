import Foundation

/// Y-axis tick values on whole numbers, so labels formatted as whole numbers never repeat.
public enum AxisTicks {
    private static let steps: [Double] = [1, 2, 5, 10, 15, 20, 30, 60, 120, 300, 600]

    /// Multiples of the smallest step from a fixed list with at most `maxCount` ticks in
    /// `lower...upper`. If that step has fewer than two multiples in the range (fewer than two whole
    /// numbers, or e.g. 16...24 with only 20 for step 5): `[floor(lower), ceil(upper)]` (two distinct
    /// values; the caller widens its domain to them).
    public static func values(lower: Double, upper: Double, maxCount: Int = 4) -> [Double] {
        let lo = min(lower, upper), hi = max(lower, upper)
        for step in steps {
            let first = (lo / step).rounded(.up)
            let last = (hi / step).rounded(.down)
            guard last >= first else { continue }
            let count = Int(last - first) + 1
            if count <= maxCount {
                return count >= 2 ? (0..<count).map { (first + Double($0)) * step } : fallback(lo, hi)
            }
        }
        return fallback(lo, hi)
    }

    private static func fallback(_ lo: Double, _ hi: Double) -> [Double] {
        let a = lo.rounded(.down), b = hi.rounded(.up)
        return [a, b > a ? b : a + 1]
    }
}
