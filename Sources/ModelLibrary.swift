import CryptoKit
import Foundation
import zlib

// Only model files are downloaded. Audio and transcripts never enter this component.
struct ModelLibrary: Sendable {
    let resources: URL
    let directory: URL

    static var standard: ModelLibrary {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return ModelLibrary(resources: Bundle.main.resourceURL ?? Bundle.main.bundleURL,
                            directory: base.appendingPathComponent("TinyScribe/Models", isDirectory: true))
    }

    func location(_ pack: ModelPack) -> URL {
        if pack.bundled { return resources.appendingPathComponent(pack.file) }
        return directory.appendingPathComponent(pack.blob + "-" + pack.file)
    }

    var installed: Set<ModelPack> {
        Set(SpeechLanguage.all.map(\.pack)).filter { available($0) }
    }

    func available(_ pack: ModelPack) -> Bool {
        FileManager.default.isReadableFile(atPath: location(pack).path)
    }

    func preferred(_ code: String?) -> SpeechLanguage {
        guard let selected = SpeechLanguage.all.first(where: { $0.id == code }), available(selected.pack) else {
            return .english
        }
        return selected
    }

    func remove(_ pack: ModelPack) throws {
        guard !pack.bundled else { throw DictationError("The built-in model stays with TinyScribe.") }
        try FileManager.default.removeItem(at: location(pack))
    }

    func download(_ language: SpeechLanguage, progress: @escaping @Sendable (Double) -> Void) async throws {
        let pack = language.pack
        guard !pack.bundled else { return }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 45
        config.timeoutIntervalForResource = 600
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let delegate = DownloadProgress(bytes: pack.bytes, progress: progress)
        let (archive, response) = try await session.download(from: pack.url, delegate: delegate)
        defer { try? FileManager.default.removeItem(at: archive) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw DictationError("Couldn’t fetch the language pack. Try again.")
        }
        try Task.checkCancellation()
        try install(archive, language: language)
    }

    func install(_ archive: URL, language: SpeechLanguage) throws {
        let pack = language.pack
        guard !pack.bundled else { throw DictationError("The built-in model cannot be replaced.") }
        let file = try FileHandle(forReadingFrom: archive)
        defer { try? file.close() }
        guard try file.seekToEnd() == UInt64(pack.bytes) else { throw DictationError("Incomplete language pack.") }
        try file.seek(toOffset: 0)
        // Match Git's object IDs in the pinned TinyASR tree, as the build does for English.
        var hash = Insecure.SHA1()
        hash.update(data: Data("blob \(pack.bytes)\0".utf8))
        while let chunk = try file.read(upToCount: 262144), !chunk.isEmpty {
            try Task.checkCancellation()
            hash.update(data: chunk)
        }
        guard hash.finalize().map({ String(format: "%02x", $0) }).joined() == pack.blob else {
            throw DictationError("This pack didn’t match the expected download. Try again.")
        }

        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let temporary = directory.appendingPathComponent(UUID().uuidString + ".partial")
        guard fm.createFile(atPath: temporary.path, contents: nil) else {
            throw DictationError("Cannot save the language pack. Check available disk space.")
        }
        defer { try? fm.removeItem(at: temporary) }
        guard let stream = gzopen(archive.path, "rb") else { throw DictationError("Cannot open language pack.") }
        defer { gzclose(stream) }
        let output = try FileHandle(forWritingTo: temporary)
        defer { try? output.close() }
        var bytes = [UInt8](repeating: 0, count: 262144)
        while true {
            try Task.checkCancellation()
            let count = bytes.withUnsafeMutableBytes { gzread(stream, $0.baseAddress, UInt32($0.count)) }
            guard count >= 0 else { throw DictationError("Cannot unpack the language model.") }
            if count == 0 { break }
            try output.write(contentsOf: Data(bytes.prefix(Int(count))))
        }
        try output.close()
        // Validate the chosen decoder with TinyASR before exposing the pack in the picker.
        let model = try SpeechModel(resources: resources, pack: pack, fileURL: temporary)
        _ = try Recognition(model: model, vocabulary: "", language: language)
        try Task.checkCancellation()
        if !available(pack) { try fm.moveItem(at: temporary, to: location(pack)) }
    }
}

private final class DownloadProgress: NSObject, URLSessionDownloadDelegate {
    let bytes: Int
    let progress: @Sendable (Double) -> Void
    init(bytes: Int, progress: @escaping @Sendable (Double) -> Void) {
        self.bytes = bytes
        self.progress = progress
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        progress(min(1, Double(totalBytesWritten) / Double(bytes)))
    }
}
