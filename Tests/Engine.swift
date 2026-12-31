import AVFoundation
import AppKit

@main
struct EngineTests {
    static func check(_ condition: Bool, _ message: String) throws {
        guard condition else { throw DictationError(message) }
    }

    static func testFormatting() throws {
        let format = Formatting(entries: [
            .init(spoken: "tiny", written: "small"),
            .init(spoken: "tiny scribe", written: "TinyScribe"),
            .init(spoken: "swift", written: "Swift"),
            .init(spoken: "my price", written: "$5")])
        try check(format.apply("Um, test tiny scribe. New paragraph. I use swift.") == "Test TinyScribe.\n\nI use Swift.", "paragraph")
        try check(format.apply("Uh, um. ") == "", "only fillers")
        try check(format.apply("My price, new line. Uh-oh! Swiftly.") == "$5\nUh-oh! Swiftly.", "literal replacement")
        try check(format.apply("Umami, uranium, and human.") == "Umami, uranium, and human.", "partial words")
        try check(Formatting(removeFillers: false, voiceBreaks: false).apply("Um, new line.") == "Um, new line.", "verbatim")
    }

    static func testShortcut() throws {
        var press = PressGesture()
        try check(press.down(active: false, now: 0) == .start, "start")
        try check(press.down(active: true, now: 0.6) == .ignore, "ignore repeat")
        try check(press.up(active: true, now: 1) == .stop, "release")
        try check(press.down(active: false, now: 2) == .start, "tap start")
        try check(press.up(active: true, now: 2.15) == .lock, "tap to lock")
        try check(press.down(active: true, now: 3) == .stop, "tap to end")
        try check(press.up(active: false, now: 3.1) == .ignore, "release after stopping")
        try check(press.down(active: false, now: 4) == .start, "restart")
        try check(press.up(active: false, now: 4.5) == .ignore, "cancel while held")
    }

    // Use the microphone's exact output settings and Core Media buffer conversion on local test speech.
    static func readFixture(_ path: String) async throws -> [Float] {
        let asset = AVURLAsset(url: URL(fileURLWithPath: path))
        let reader = try AVAssetReader(asset: asset)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else {
            throw DictationError("Missing synthetic audio")
        }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: Microphone.audioSettings)
        reader.add(output)
        guard reader.startReading() else { throw DictationError("Reader failed.") }
        var result: [Float] = []
        while let buffer = output.copyNextSampleBuffer() {
            guard let samples = Microphone.samples(in: buffer) else { throw DictationError("Wrong sample format.") }
            result.append(contentsOf: samples)
        }
        try check(reader.status == .completed && result.count > 16000, "Failed to convert fixture.")
        return result
    }

    static func recognize(_ samples: [Float], with model: EnglishModel, preview: Bool) throws -> String {
        let start = Date()
        let engine = try Recognition(model: model, vocabulary: "TinyScribe", preview: preview)
        var previews = 0
        for index in stride(from: 0, to: samples.count, by: 512) {
            if let text = try engine.push(Array(samples[index..<min(index+512, samples.count)])), !text.isEmpty { previews += 1 }
        }
        let end = Date()
        let text = try engine.finish()
        print(String(format: "%.2fs of audio in %.3fs (%.3fs finish), %d previews", Double(samples.count)/16000, -start.timeIntervalSinceNow, -end.timeIntervalSinceNow, previews), String(text.prefix(180)))
        try check(preview == (previews > 0), "preview setting")
        return text
    }

    static func run() async throws {
        try testFormatting()
        try testShortcut()
        let model = try EnglishModel(resources: URL(fileURLWithPath: CommandLine.arguments[1]))
        let silence = try Recognition(model: model, vocabulary: "")
        try silence.push([Float](repeating: 0, count: 32_000))
        try check(try silence.finish().isEmpty, "silence")
        for path in CommandLine.arguments.dropFirst(2) {
            let samples = try await readFixture(path)
            let text = try recognize(samples, with: model, preview: true)
            if path.hasSuffix("english-speech.wav") {
                try check(text.localizedCaseInsensitiveContains("country") && text.localizedCaseInsensitiveContains("americans"), "Speech sample")
                continue
            }
            try check(text.localizedCaseInsensitiveContains("dictation") && text.localizedCaseInsensitiveContains("report"),
                      "Expected dictation and report from " + path)
            if path.contains("Samantha") {
                let noPreview = try recognize(samples, with: model, preview: false)
                try check(noPreview == text, "preview altered final result")
                let long = try recognize(Array(repeating: samples + [Float](repeating: 0, count: 8000), count: 7).flatMap { $0 }, with: model, preview: true)
                try check(long.lowercased().components(separatedBy: "dictation").count == 8, "long utterance lost words")
            }
        }
        print("Passed formatting, shortcut, silence, conversion, preview and full-context English checks.")
    }

    static func main() async {
        do { try await run() }
        catch { print("Test failed:", error.localizedDescription); exit(1) }
    }
}
