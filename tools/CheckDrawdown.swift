import Foundation

@main
enum CheckDrawdown {
    static func main() {
        check([100, 80, 90, 120], series: [0, -20, -10, 0], depth: 20, bars: 2)
        check([100, 90, 100, 90, 80, 70], series: [0, -10, 0, -10, -20, -30], depth: 30, bars: 3)
        check([100, 110, 120, 130], series: [0, 0, 0, 0], depth: 0, bars: 0)
        check([80, 100, 75, 100], series: [0, 0, -25, 0], depth: 25, bars: 1)
        check([100, 50], series: [0, -50], depth: 50, bars: 1)
        check([], series: [], depth: 0, bars: 0)
    }

    static func check(_ values: [Double], series: [Double], depth: Double, bars: Int) {
        let result = StockSageDrawdown.underwater(values)
        guard result.series.count == series.count,
              zip(result.series, series).allSatisfy({ abs($0 - $1) < 1e-9 }),
              abs(result.maxDrawdown - depth) < 1e-9,
              result.longestUnderwaterBars == bars else {
            print("FAIL \(values) expected \(series), depth \(depth)%, longest run \(bars), got \(result)")
            exit(1)
        }
        let curve = result.series.map { String(format: "%g%%", $0) }.joined(separator: ", ")
        print("PASS \(values) → [\(curve)]  longest run \(result.longestUnderwaterBars)")
    }
}
