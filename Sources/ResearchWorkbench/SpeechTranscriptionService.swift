import AVFoundation
import Foundation
import Speech

@MainActor
final class SpeechTranscriptionService: ObservableObject {
    @Published var transcript = ""
    @Published var isRecording = false
    @Published var status = "就绪"

    private let audioEngine = AVAudioEngine()
    private var recognitionTask: SFSpeechRecognitionTask?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var audioFile: AVAudioFile?
    private(set) var recordedURL: URL?

    func start(localeIdentifier: String = "zh-CN") async throws {
        guard !isRecording else { return }
        let speechAllowed = await requestSpeechAuthorization()
        let microphoneAllowed = await AVCaptureDevice.requestAccess(for: .audio)
        guard speechAllowed && microphoneAllowed else {
            throw ServiceError.message("需要麦克风与语音识别权限")
        }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier)), recognizer.isAvailable else {
            throw ServiceError.message("当前语言的语音识别暂不可用")
        }

        transcript = ""
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        recognitionRequest = request

        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ResearchWorkbench/Recordings", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("meeting-\(ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-"))").appendingPathExtension("caf")
        recordedURL = url

        let input = audioEngine.inputNode
        let format = input.outputFormat(forBus: 0)
        audioFile = try AVAudioFile(forWriting: url, settings: format.settings)
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1_024, format: format) { [weak self] buffer, _ in
            request.append(buffer)
            try? self?.audioFile?.write(from: buffer)
        }

        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            Task { @MainActor in
                if let result { self?.transcript = result.bestTranscription.formattedString }
                if let error { self?.status = "识别提示：\(error.localizedDescription)" }
            }
        }
        audioEngine.prepare()
        try audioEngine.start()
        isRecording = true
        status = "录音与实时转写中"
    }

    func stop() {
        guard isRecording else { return }
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        recognitionRequest?.endAudio()
        recognitionTask?.finish()
        recognitionRequest = nil
        recognitionTask = nil
        audioFile = nil
        isRecording = false
        status = "已停止"
    }

    func transcribe(file url: URL, localeIdentifier: String = "zh-CN") async throws -> String {
        let allowed = await requestSpeechAuthorization()
        guard allowed else { throw ServiceError.message("需要语音识别权限") }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier)) else {
            throw ServiceError.message("无法创建语音识别器")
        }
        status = "正在转写 \(url.lastPathComponent)…"
        return try await withCheckedThrowingContinuation { continuation in
            let request = SFSpeechURLRecognitionRequest(url: url)
            request.shouldReportPartialResults = false
            request.addsPunctuation = true
            recognizer.recognitionTask(with: request) { [weak self] result, error in
                if let result, result.isFinal {
                    Task { @MainActor in self?.status = "转写完成" }
                    continuation.resume(returning: result.bestTranscription.formattedString)
                } else if let error {
                    Task { @MainActor in self?.status = "转写失败" }
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func requestSpeechAuthorization() async -> Bool {
        if SFSpeechRecognizer.authorizationStatus() == .authorized { return true }
        return await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }
}
