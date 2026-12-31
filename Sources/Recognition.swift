import Foundation

struct DictationError: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

private struct Word: Decodable {
    let text: String
    let join: Bool?
}

private struct Event: Decodable {
    let type: String
    let words: [Word]?
    let open: [Word]?
    let tail: [Word]?
}

// Use a single serial queue for the model and its sessions. TinyASR owns all returned strings.
final class SpeechModel {
    fileprivate let handle: OpaquePointer

    let pack: ModelPack

    init(resources: URL, pack: ModelPack = SpeechLanguage.english.pack, fileURL: URL? = nil) throws {
        self.pack = pack
        var error = [CChar](repeating: 0, count: 512)
        func path(_ file: String) -> String { resources.appendingPathComponent(file).path }
        guard let handle = tinyasr_load_file(fileURL?.path ?? path(pack.file), path("silero_vad.onnx"), &error, error.count) else {
            throw DictationError("Cannot load TinyASR. " + String(cString: error))
        }
        guard tinyasr_set_para_file(handle, path("tinypar.tpar"), &error, error.count) == 1 else {
            tinyasr_free(handle)
            throw DictationError("Cannot load paragraph model. " + String(cString: error))
        }
        self.handle = handle
        tinyasr_set_threads(handle, 4)
    }

    deinit { tinyasr_free(handle) }
}

final class Recognition {
    private let model: SpeechModel
    private let session: OpaquePointer?
    private let file: OpaquePointer
    private var finalText = ""
    private var pending: [Float] = []
    private var committed = ""
    private var partial = ""
    private let decoder = JSONDecoder()
    private var peak: Float = 0

    init(model: SpeechModel, vocabulary: String, preview: Bool = true,
         language: SpeechLanguage = .english) throws {
        guard model.pack == language.pack else { throw DictationError("Wrong pack for " + language.name) }
        self.model = model
        var error = [CChar](repeating: 0, count: 512)
        guard let file = tinyasr_file_new(model.handle, language.id, 4, &error, error.count) else {
            throw DictationError("Cannot start \(language.name) dictation. " + String(cString: error))
        }
        let live = preview ? tinyasr_session_new(model.handle, language.id, nil, 1, 1, &error, error.count) : nil
        if preview && live == nil {
            tinyasr_file_free(file)
            throw DictationError("Cannot start live preview. " + String(cString: error))
        }
        self.file = file
        session = live
        if !vocabulary.isEmpty {
            tinyasr_file_set_context(file, vocabulary, nil, nil, 0)
            if let session { tinyasr_session_set_context(session, vocabulary, nil, nil, 0) }
        }
    }

    deinit {
        tinyasr_session_free(session)
        tinyasr_file_free(file)
    }

    @discardableResult
    func push(_ samples: [Float]) throws -> String? {
        guard !samples.isEmpty else { return nil }
        for sample in samples { peak = max(peak, abs(sample)) }
        // Feed the full-context pass in large blocks to give VAD enough look-ahead.
        pending.append(contentsOf: samples)
        if pending.count >= 16_000 * 20 { try flush() }
        guard let session else { return nil }
        return try samples.withUnsafeBufferPointer { buffer in
            return try parse(tinyasr_session_push(session, buffer.baseAddress, buffer.count))
        }
    }

    func finish() throws -> String {
        guard peak >= 0.0001 else { return "" }
        // Keep the last speech segment away from the end of the file.
        pending.append(contentsOf: repeatElement(0, count: 16_000))
        try flush()
        tinyasr_file_finish(file)
        try drain()
        return finalText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func flush() throws {
        pending.withUnsafeBufferPointer { tinyasr_file_push(file, $0.baseAddress, $0.count) }
        pending.removeAll(keepingCapacity: true)
        try drain()
    }

    private func drain() throws {
        while let result = tinyasr_file_next(file) {
            let words = try decoder.decode([Word].self, from: Data(bytes: result, count: strlen(result)))
            append(words, to: &finalText)
        }
    }

    private func parse(_ pointer: UnsafePointer<CChar>?) throws -> String? {
        guard let pointer else { throw DictationError("TinyASR stopped unexpectedly.") }
        if pointer[0] == 91 && pointer[1] == 93 { return nil }
        let events = try decoder.decode([Event].self, from: Data(bytes: pointer, count: strlen(pointer)))
        var changed = false
        for event in events {
            switch event.type {
            case "replace", "commit":
                if event.type == "replace" { committed = "" }
                partial = ""
                append(event.words ?? [], to: &committed)
            case "partial":
                partial = ""
                append((event.open ?? []) + (event.tail ?? []), to: &partial, after: !committed.isEmpty)
            default: continue
            }
            changed = true
        }
        return changed ? committed + partial : nil
    }

    private func append(_ words: [Word], to text: inout String, after: Bool = false) {
        for word in words {
            if (after || !text.isEmpty) && word.join != true && !text.hasSuffix("\n") && !word.text.hasPrefix("\n") {
                text += " "
            }
            text += word.text
        }
    }
}
