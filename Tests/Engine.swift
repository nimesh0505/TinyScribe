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
        let portuguese = format.forLanguage(SpeechLanguage.all.first { $0.id == "pt" }!)
        try check(portuguese.apply("Um teste tiny scribe, new line.") == "Um teste TinyScribe, new line.", "Keep Portuguese words and dictionary")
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

    static func recognize(_ samples: [Float], with model: SpeechModel, preview: Bool, language: SpeechLanguage = .english) throws -> String {
        let start = Date()
        let engine = try Recognition(model: model, vocabulary: "TinyScribe", preview: preview, language: language)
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

    static func languages(resources: URL, network: Bool) async throws {
        let cache = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: cache) }
        let library = ModelLibrary(resources: resources, directory: cache)
        let choices = SpeechLanguage.all
        try check(choices.count == 94 && Set(choices.map(\.id)).count == 94, "Unique decoder choices")
        try check(Set(choices.map(\.pack)).count == 37, "Distinct language packs")
        try check(library.installed.count == 1 && library.preferred(nil).id == "en", "Default language")
        try check(library.preferred("ru").id == "ru" && library.preferred("uk").id == "uk", "Bundled languages")
        try check(library.preferred("hi").isEnglish, "Missing pack should fall back")
        try check(choices.contains { $0.id == "hi" && $0.matches("हिन्दी") } ||
                  choices.contains { $0.id == "hi" && $0.matches("हिंदी") }, "Native language search")
        let bad = cache.appendingPathComponent("bad.gz")
        try Data("incomplete".utf8).write(to: bad)
        let hindi = choices.first { $0.id == "hi" }!
        var refused = false
        do { try library.install(bad, language: hindi) } catch { refused = true }
        try check(refused && !library.available(hindi.pack), "Reject truncated model")
        for lang in choices where lang.pack.bundled {
            let model = try SpeechModel(resources: resources)
            _ = try Recognition(model: model, vocabulary: "", language: lang)
        }
        print("Passed catalog, native search, built-in languages, missing and damaged pack checks.")
        guard network else { return }
        let examples = [("hi", "Hindi"), ("es", "Spanish"), ("zh-Hans", "Chinese")]
        for (id, name) in examples {
            let lang = choices.first { $0.id == id }!
            print("Testing download and installation of", name)
            try await library.download(lang) { _ in }
            let pack = lang.pack
            let model = try SpeechModel(resources: resources, pack: pack, fileURL: library.location(pack))
            for variant in choices where variant.pack == pack {
                try check(library.preferred(variant.id) == variant, "Pack sharing")
                _ = try Recognition(model: model, vocabulary: "", language: variant)
            }
            let input = try await readFixture(".build/test/" + name + ".aiff")
            let result = try recognize(input, with: model, preview: true, language: lang)
            try check(!result.isEmpty, "Expected " + name + " text")
            try library.remove(pack)
            try check(!library.available(pack), "Pack cleanup")
        }
    }

    static func run() async throws {
        try testFormatting()
        try testShortcut()
        let resources = URL(fileURLWithPath: CommandLine.arguments[1])
        try await languages(resources: resources, network: CommandLine.arguments.contains("--languages"))
        if CommandLine.arguments.contains("--languages") { return }
        let model = try SpeechModel(resources: resources)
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
