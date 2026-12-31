import Foundation

/// Text in the encodings that Chinese Windows and older apps wrote: GB2312, GBK and GB18030, of which the last includes the others.
enum OldChinese {
    /// nil when it is something else. Nearly any bytes can be read as Chinese, so most of the characters have to be common ones:
    /// text from Taiwan or Western Europe would otherwise show up as nonsense, and be saved like that.
    static func text(_ data: Data) -> String? {
        let bytes = [UInt8](data)
        var index = 0, common = 0, all = 0
        while index < bytes.count {
            let first = bytes[index]
            // No text has these.
            if first == 0 || first == 0x80 || first == 0xFF { return nil }
            guard first > 0x80 else { index += 1; continue }
            guard index + 1 < bytes.count else { return nil }
            let second = bytes[index + 1]
            all += 1
            // Punctuation, full-width letters and the 3755 most used characters.
            if second >= 0xA1, second != 0xFF, (0xA1...0xA3).contains(first) || (0xB0...0xD7).contains(first) { common += 1 }
            index += (0x30...0x39).contains(second) ? 4 : 2
        }
        guard all > 0, common * 10 >= all * 7 else { return nil }
        return String(data: data, encoding: encoding)
    }

    static let encoding = String.Encoding(rawValue: 0x8000_0632)
}
