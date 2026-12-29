import AppKit
import ClipDrawerUI

private let samples: [(name: String, lines: [String])] = [
    ("Chinese", ["今天下午三点在二楼会议室讨论新版界面，请提前准备好截图。", "订单已发货，预计周五送达，运费十二元。", "設定完成後，請重新啟動應用程式。"]),
    ("English", ["The quick brown fox jumps over the lazy dog.", "Total: $1,284.50 (incl. 7% VAT), due 2026-12-31", "git commit -m \"Fix the save dialog\" --no-verify"]),
    ("Thai", ["สวัสดีครับ วันนี้อากาศดีมาก", "กรุณาชำระเงินภายในวันที่ 31 ธันวาคม", "ราคารวมภาษีมูลค่าเพิ่มแล้ว 1,250 บาท"]),
    ("Chinese and English", ["在 Settings 里打开 iCloud Drive 同步", "版本 0.9.0 的 PR 已经 merge 到 main 分支"]),
    ("Thai and English", ["ดาวน์โหลดไฟล์ PDF ได้ที่ Google Drive", "ส่งอีเมลถึงทีม Support ก่อน 5:00 PM"]),
    ("Chinese next to Thai", ["曼谷素万那普机场", "สนามบินสุวรรณภูมิ กรุงเทพ", "请在入境前填写表格", "กรุณากรอกแบบฟอร์มก่อนเข้าประเทศ"]),
]

/// Text as an app would show it, `size` pixels high.
@MainActor
private func picture(_ lines: [String], size: CGFloat, isDark: Bool) -> Data? {
    let font = NSFont.systemFont(ofSize: size), step = (size * 2).rounded()
    let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: isDark ? NSColor(white: 0.88, alpha: 1) : NSColor(white: 0.15, alpha: 1)]
    let width = lines.map { ($0 as NSString).size(withAttributes: attributes).width }.max() ?? 0
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width + size * 4), pixelsHigh: Int(step * CGFloat(lines.count) + size * 2), bitsPerSample: 8,
                                     samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
          let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = context
    (isDark ? NSColor(white: 0.12, alpha: 1) : .white).setFill()
    NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh).fill()
    for (index, line) in lines.enumerated() {
        (line as NSString).draw(at: NSPoint(x: size * 2, y: CGFloat(rep.pixelsHigh) - size - step * CGFloat(index + 1) + size * 0.3), withAttributes: attributes)
    }
    return rep.representation(using: .png, properties: [:])
}

/// How many characters have to be changed, added or removed. Spaces do not count.
private func mistakes(_ read: String, _ wanted: String) -> (errors: Int, of: Int) {
    let a = read.unicodeScalars.filter { !$0.properties.isWhitespace }, b = wanted.unicodeScalars.filter { !$0.properties.isWhitespace }
    var row = Array(0...b.count)
    for (i, left) in a.enumerated() {
        var corner = row[0]
        row[0] = i + 1
        for (j, right) in b.enumerated() {
            let next = min(row[j] + 1, row[j + 1] + 1, corner + (left == right ? 0 : 1))
            corner = row[j + 1]
            row[j + 1] = next
        }
    }
    return (row[b.count], b.count)
}

/// Prints how many characters come out wrong, and what was read wherever something did.
@MainActor
func measureReading() async throws -> Bool {
    print("languages this Mac reads: \(ReadingRehearsal.languages.joined(separator: " "))")
    var passed = true
    for (name, lines) in samples {
        for size in [13, 16, 26, 32] as [CGFloat] {
            for isDark in [false, true] {
                guard let png = picture(lines, size: size, isDark: isDark) else { return false }
                let start = Date(), wanted = lines.joined(separator: "\n"), read = await ReadingRehearsal.text(in: png)
                let (errors, all) = mistakes(read ?? "", wanted)
                print(String(format: "%@, %.0f px, %@: %.1f%% wrong (%d of %d), %.1f s", name, size, isDark ? "dark" : "light",
                             Double(errors) / Double(all) * 100, errors, all, -start.timeIntervalSinceNow))
                if errors > 0 { print("      " + (read ?? "failed").replacingOccurrences(of: "\n", with: " | ")) }
                if read?.isEmpty != false { passed = false }
                fflush(stdout)
            }
        }
    }
    return passed
}
