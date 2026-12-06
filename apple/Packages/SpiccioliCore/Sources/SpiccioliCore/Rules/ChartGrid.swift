import Foundation

/// The few round lines behind a chart: 1.000 and 2.000 €, never 1.137 and 2.274.
public enum ChartGrid {
    /// Multiples of one round step (1, 2 or 5 times a power of ten) from the step up to `top`,
    /// `count` of them at most. Nothing when `top` or `count` is not positive.
    public static func lines(upTo top: Decimal, count: Int) -> [Decimal] {
        guard top > 0, count > 0 else { return [] }
        let step = roundStep(atLeast: top / Decimal(count))
        var lines: [Decimal] = []
        var line = step
        while line <= top {
            lines.append(line)
            line += step
        }
        return lines
    }

    /// The smallest 1, 2 or 5 times a power of ten that is at least `raw`.
    private static func roundStep(atLeast raw: Decimal) -> Decimal {
        var power = Decimal(1)
        while power * 10 <= raw { power *= 10 }
        while power > raw { power /= 10 }
        return [1, 2, 5, 10].map { power * Decimal($0) }.first { $0 >= raw } ?? power * 10
    }
}
