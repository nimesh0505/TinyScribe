import AVFoundation

// Capture, delivery and decoding have separate queues. A slow full-context pass must not drop microphone buffers.
final class Microphone: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate {
    private let control = DispatchQueue(label: "TinyScribe.microphone", qos: .userInitiated)
    private let delivery = DispatchQueue(label: "TinyScribe.samples", qos: .userInitiated)
    private var session: AVCaptureSession?
    private var output: AVCaptureAudioDataOutput?
    private var onSamples: (([Float]) -> Void)?
    private var onFailure: ((String) -> Void)?

    static let audioSettings: [String: Any] = [
        AVFormatIDKey: kAudioFormatLinearPCM, AVNumberOfChannelsKey: 1,
        AVSampleRateKey: 16_000.0, AVLinearPCMBitDepthKey: 32,
        AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false,
        AVLinearPCMIsNonInterleaved: false
    ]

    func start(samples: @escaping ([Float]) -> Void, failure: @escaping (String) -> Void) {
        control.async { [self] in
            do {
                guard let device = AVCaptureDevice.default(for: .audio) else {
                    throw DictationError("Connect a microphone and try again.")
                }
                let input = try AVCaptureDeviceInput(device: device)
                let session = AVCaptureSession()
                let output = AVCaptureAudioDataOutput()
                output.audioSettings = Self.audioSettings
                guard session.canAddInput(input) else { throw DictationError("Microphone unavailable.") }
                session.addInput(input)
                guard session.canAddOutput(output) else { throw DictationError("Cannot configure microphone.") }
                session.addOutput(output)
                delivery.sync {
                    onSamples = samples
                    onFailure = failure
                }
                output.setSampleBufferDelegate(self, queue: delivery)
                self.output = output
                self.session = session
                session.startRunning()
                if !session.isRunning { failure("Could not start the microphone.") }
            } catch { failure(error.localizedDescription) }
        }
    }

    func stop(completion: @escaping () -> Void) {
        control.async { [self] in
            session?.stopRunning()
            output?.setSampleBufferDelegate(nil, queue: nil)
            session = nil
            output = nil
            delivery.async { [self] in
                onSamples = nil
                onFailure = nil
                completion()
            }
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let values = Self.samples(in: buffer) else {
            onFailure?("Unsupported microphone format. Try another input device.")
            onFailure = nil
            return
        }
        if !values.isEmpty { onSamples?(values) }
    }

    static func samples(in buffer: CMSampleBuffer) -> [Float]? {
        guard let description = CMSampleBufferGetFormatDescription(buffer),
              let format = CMAudioFormatDescriptionGetStreamBasicDescription(description)?.pointee,
              format.mFormatID == kAudioFormatLinearPCM,
              format.mSampleRate == 16_000, format.mChannelsPerFrame == 1,
              format.mBitsPerChannel == 32, format.mFormatFlags & kAudioFormatFlagIsFloat != 0,
              let data = CMSampleBufferGetDataBuffer(buffer) else { return nil }
        let size = CMBlockBufferGetDataLength(data)
        guard size > 0, size % MemoryLayout<Float>.size == 0 else { return [] }
        var samples = [Float](repeating: 0, count: size / MemoryLayout<Float>.size)
        let status = samples.withUnsafeMutableBytes {
            CMBlockBufferCopyDataBytes(data, atOffset: 0, dataLength: size, destination: $0.baseAddress!)
        }
        return status == noErr ? samples : nil
    }
}

// The model stays warm between consecutive dictations and is released after one minute idle.
final class Transcriber {
    private let queue = DispatchQueue(label: "TinyScribe.recognition", qos: .userInitiated)
    private var model: SpeechModel?
    private var recognition: Recognition?
    private var generation = 0
    private var lastMeter = 0.0
    private var failure: ((String) -> Void)?
    private var update: ((Float, String?) -> Void)?
    private var meter: Float = 0

    func begin(language: SpeechLanguage, format: Formatting, preview: Bool, update: @escaping (Float, String?) -> Void,
               failure: @escaping (String) -> Void) {
        queue.async { [self] in
            generation += 1
            lastMeter = 0
            meter = 0
            self.failure = failure
            self.update = update
            do {
                let library = ModelLibrary.standard
                if model?.pack != language.pack { model = nil }
                let current = try model ?? SpeechModel(resources: library.resources, pack: language.pack,
                                                        fileURL: library.location(language.pack))
                model = current
                recognition = try Recognition(model: current, vocabulary: format.vocabulary, preview: preview, language: language)
            } catch { failure(error.localizedDescription) }
        }
    }

    func feed(_ samples: [Float]) {
        queue.async { [self] in
            guard let recognition else { return }
            do {
                let preview = try recognition.push(samples)
                let rms = sqrt(samples.reduce(Float(0)) { $0 + $1 * $1 } / Float(max(1, samples.count)))
                meter = max(meter, min(1, sqrt(rms * 7)))
                let now = ProcessInfo.processInfo.systemUptime
                if now - lastMeter >= 0.055 || preview != nil {
                    update?(meter, preview)
                    lastMeter = now
                    meter = 0
                }
            } catch {
                self.recognition = nil
                failure?(error.localizedDescription)
            }
        }
    }

    func end(cancel: Bool, completion: @escaping (Result<String, Error>) -> Void) {
        queue.async { [self] in
            let result = Result { () throws -> String in
                if cancel { return "" }
                guard let recognition else { throw DictationError("Could not recognize audio.") }
                return try recognition.finish()
            }
            recognition = nil
            failure = nil
            update = nil
            let token = generation
            queue.asyncAfter(deadline: .now() + 60) { [weak self] in
                if self?.generation == token { self?.model = nil }
            }
            completion(result)
        }
    }
}
