import AppKit
import ClipDrawerCore
import CoreML
import Vision

/// Finds the text and the QR codes in a picture, with what macOS has built in. Nothing leaves this Mac.
/// It happens in a short-lived second process, because the memory Vision takes is not given back before the process ends.
public enum TextReader {
    struct Found: Codable {
        var lines: [TextLine] = []
        var codes: [String] = []

        /// What to copy: the text, and then each code that does not say the same.
        var text: String {
            let text = TextLines.joined(lines)
            return ([text] + codes.filter { !text.contains($0) }).filter { !$0.isEmpty }.joined(separator: "\n")
        }
    }

    private static let option = "--read-text"
    /// Chinese can only be combined with English, and Thai is read by itself.
    private static let languages = [["zh-Hans", "zh-Hant", "en-US"], ["th-TH", "en-US"]]

    nonisolated(unsafe) private static var ownHelper: URL?
    /// For tools that are not the app, but can answer in its place.
    public static func useThisProgram() { ownHelper = Bundle.main.executableURL }

    /// nil when it failed. Without a helper, as in tests, it is read in this process.
    static func read(_ png: Data, helper: URL?) async -> Found? {
        await Task.detached(priority: .userInitiated) {
            guard let helper = helper ?? ownHelper else { return find(in: png) }
            return run(helper, png)
        }.value
    }

    private static func run(_ helper: URL, _ png: Data, limit: TimeInterval = 60) -> Found? {
        guard let input = try? PixelFile(), let output = try? PixelFile() else { return nil }
        let process = Process(), ended = DispatchSemaphore(value: 0)
        do {
            try input.handle.write(contentsOf: png)
            try input.handle.seek(toOffset: 0)
            process.executableURL = helper
            process.arguments = [option]
            process.standardInput = input.handle
            process.standardOutput = output.handle
            process.standardError = FileHandle.nullDevice
            process.terminationHandler = { _ in ended.signal() }
            try process.run()
        } catch { return nil }
        guard ended.wait(timeout: .now() + limit) == .success else {
            process.terminate()
            return nil
        }
        guard process.terminationReason == .exit, process.terminationStatus == 0, let json = try? output.mappedAsWritten() else { return nil }
        return try? JSONDecoder().decode(Found.self, from: json)
    }

    /// The other process's side. Returns its exit status, or nil when the app was started normally.
    public static func run(_ arguments: [String]) -> Int32? {
        guard arguments.count == 2, arguments[1] == option else { return nil }
        guard let png = try? FileHandle.standardInput.readToEnd(), let found = find(in: png), let json = try? JSONEncoder().encode(found) else { return 1 }
        do { try FileHandle.standardOutput.write(contentsOf: json) } catch { return 1 }
        return 0
    }

    static func find(in png: Data) -> Found? {
        guard let image = Images.Compressed(png)?.full() else { return nil }
        // Vision overlooks whole lines of small text and finds them at twice the size, but reads some others better as they are.
        let sizes = [enlarged(image), image].compactMap { $0 }.map(Parts.init)
        let available = Set((try? VNRecognizeTextRequest().supportedRecognitionLanguages()) ?? [])
        var readings: [[TextLine]] = [], problem: Error?, worked = false
        for wanted in languages {
            let known = wanted.filter(available.contains)
            // A Mac that does not know Thai needs no second reading.
            guard known.first == wanted.first else { readings.append([]); continue }
            var found: [[TextLine]] = []
            for parts in sizes {
                // The other readings may still work.
                do { found.append(try parts.read(known)) } catch { problem = error }
            }
            worked = worked || !found.isEmpty
            readings.append(found.count == 2 ? TextLines.surer(found[0], found[1]) : found.first ?? [])
        }
        if let problem { NSLog("Reading text failed%@: %@", worked ? " in part" : "", "\(problem)") }
        guard worked else { return nil }
        let codes = VNDetectBarcodesRequest()
        codes.symbologies = [.qr]
        // Text is still worth something without them.
        try? VNImageRequestHandler(cgImage: image).perform([codes])
        return Found(lines: TextLines.merged(readings[0], readings[1]), codes: (codes.results ?? []).compactMap(\.payloadStringValue))
    }
}

extension TextReader {
    /// A picture in parts that are small enough for Vision.
    private struct Parts {
        let image: CGImage
        let tiles: [(tile: TextTiles.Tile, handler: VNImageRequestHandler)]

        init(_ image: CGImage) {
            self.image = image
            let all = TextTiles.tiles(width: image.width, height: image.height)
            tiles = all.compactMap { tile in
                let part = all.count == 1 ? image : image.cropping(to: CGRect(x: tile.x, y: tile.y, width: tile.width, height: tile.height))
                return part.map { (tile, VNImageRequestHandler(cgImage: $0)) }
            }
        }

        func read(_ languages: [String]) throws -> [TextLine] {
            let found = try tiles.map { tile, handler in
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.recognitionLanguages = languages
                request.usesLanguageCorrection = true
                do { try handler.perform([request]) } catch {
                    // A virtual machine may have neither a Neural Engine nor a graphics chip that Vision can use.
                    for (stage, devices) in try request.supportedComputeStageDevices {
                        let processor = devices.first { if case .cpu = $0 { true } else { false } }
                        if let processor { request.setComputeDevice(processor, for: stage) }
                    }
                    try handler.perform([request])
                }
                return (tile: tile, lines: (request.results ?? []).compactMap { result -> TextLine? in
                    guard let best = result.topCandidates(1).first else { return nil }
                    let box = result.boundingBox
                    return TextLine(text: best.string, confidence: Double(best.confidence), x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height)
                })
            }
            return TextTiles.whole(found, width: image.width, height: image.height)
        }
    }

    /// nil when it is large enough.
    private static func enlarged(_ image: CGImage) -> CGImage? {
        guard image.width * image.height <= 4_000_000, let context = Images.context(width: image.width * 2, height: image.height * 2) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: context.width, height: context.height))
        return context.makeImage()
    }
}

/// For measuring how well it reads.
package enum ReadingRehearsal {
    package static var languages: [String] { (try? VNRecognizeTextRequest().supportedRecognitionLanguages()) ?? [] }
    package static func text(in png: Data) async -> String? { await TextReader.read(png, helper: nil)?.text }
}
