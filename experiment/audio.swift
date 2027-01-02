// What six looping recordings cost to play, as the app wires them, rendered offline to a 48 kHz output.
import AVFoundation
func cpu() -> Double { var u = rusage(); getrusage(RUSAGE_SELF, &u); return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6 }
let loops = ["crickets": 60.0, "fire": 80, "rain": 66, "stream": 70, "waves": 80, "wind": 80]
func run(_ folder: String, _ ext: String, _ names: [String], _ rate: Double, out: Double) throws -> Double {
    let engine = AVAudioEngine(), mixer = AVAudioMixerNode()
    try engine.enableManualRenderingMode(.offline, format: AVAudioFormat(standardFormatWithSampleRate: out, channels: 2)!, maximumFrameCount: 4096)
    let limiter = AVAudioUnitEffect(audioComponentDescription: AudioComponentDescription(componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_PeakLimiter, componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0))
    let f = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!
    engine.attach(mixer); engine.attach(limiter)
    engine.connect(mixer, to: limiter, format: f); engine.connect(limiter, to: engine.mainMixerNode, format: f)
    var players: [AVAudioPlayerNode] = []
    for n in names {
        let file = try AVAudioFile(forReading: URL(fileURLWithPath: "\(folder)/\(n).\(ext)")), p = AVAudioPlayerNode(), r = file.processingFormat.sampleRate
        guard file.length >= Int64((0.2 + loops[n]!) * r) else { fatalError("short \(n) \(file.length) \(r)") }
        engine.attach(p); engine.connect(p, to: mixer, format: file.processingFormat)
        for _ in 0..<3 { p.scheduleSegment(file, startingFrame: Int64(0.2 * r), frameCount: AVAudioFrameCount(loops[n]! * r), at: nil) }
        players.append(p)
    }
    try engine.start(); players.forEach { $0.play() }
    let b = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: 4096)!
    let t = cpu(); var done = 0.0
    while done < 120 { _ = try engine.renderOffline(4096, to: b); done += 4096 / out }
    return (cpu() - t) / 120 * 100
}
let all = loops.keys.sorted(), m4a = "old/Resources/Sounds", caf = "Resources/Sounds"
for names in [["rain"], all] { for out in [48000.0, 44100] { for round in 1...2 {
    print("AUDIO \(names.count) sound(s), output \(out), round \(round): AAC", try! run(m4a, "m4a", names, 44100, out: out), "% Opus", try! run(caf, "caf", names, 48000, out: out), "%")
} } }
