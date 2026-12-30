// Measures how often the A key finds the exact outline of something that was only roughly selected.
// Usage: swiftc -O -parse-as-library scripts/fit.swift Sources/ClipDrawerCore/PixelGrid.swift Sources/ClipDrawerCore/PixelFit.swift -o .build/fit && .build/fit <truth.json>
// The file names a screenshot next to it and the outlines in it: {"picture", "scale", "items": [{"kind", "rect": [left, top, right, bottom]}]}
import CoreGraphics
import Foundation
import ImageIO

private struct Truth: Decodable {
    struct Item: Decodable { var kind: String; var rect: [Int] }
    var picture: String, scale: Int, items: [Item]
}

@main
enum Measure {
    static func main() throws {
        let url = URL(fileURLWithPath: CommandLine.arguments[1]), truth = try JSONDecoder().decode(Truth.self, from: Data(contentsOf: url))
        let source = CGImageSourceCreateWithURL(url.deletingLastPathComponent().appendingPathComponent(truth.picture) as CFURL, nil)!
        let image = CGImageSourceCreateImageAtIndex(source, 0, nil)!, width = image.width, height = image.height
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let grid = PixelGrid(base: context.data!, width: width, height: height, bytesPerRow: width * 4)
        // The same hands every time.
        var seed: UInt64 = 42
        func random(_ from: Double, _ to: Double) -> Double {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return from + (to - from) * Double(seed >> 33) / Double(1 << 31)
        }
        var counts: [String: (good: Int, all: Int)] = [:], slowest = 0.0
        for (number, item) in truth.items.enumerated() {
            let want = item.rect, limit = [Double(want[2] - want[0]) / 4, Double(want[3] - want[1]) / 4]
            var misses: [String] = [], good = 0, all = 0
            // Points outward.
            for (hand, from, to) in [("near", -6.0, 6.0), ("rough", -12.0, 12.0), ("around", -2.0, 24.0)] {
                for _ in 0..<12 {
                    let off = (0..<4).map { Int(max(random(from, to) * Double(truth.scale), -limit[$0 % 2])) }
                    let start = PixelGrid.Box(left: want[0] - off[0], top: want[1] - off[1], right: want[2] + off[2], bottom: want[3] + off[3]), now = Date()
                    let found = grid.fitted(start, reach: 28 * truth.scale)
                    slowest = max(slowest, -now.timeIntervalSinceNow)
                    let isGood = zip([found.left, found.top, found.right, found.bottom], want).allSatisfy { abs($0 - $1) <= 1 }
                    all += 1
                    if isGood { good += 1 } else { misses.append("\(hand) \(start) -> \(found)") }
                    for key in ["all", hand, item.kind] { counts[key, default: (0, 0)].all += 1; if isGood { counts[key]!.good += 1 } }
                }
            }
            if !misses.isEmpty { print("\(number) \(item.kind) \(want): \(good) of \(all). " + misses.prefix(2).joined(separator: "; ").replacingOccurrences(of: "Box", with: "")) }
        }
        for (key, count) in counts.sorted(by: { $0.key < $1.key }) { print("\(key): \(count.good * 100 / count.all)% of \(count.all)") }
        print(String(format: "slowest %.1f ms", slowest * 1000))
    }
}
