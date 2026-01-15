import Foundation

@MainActor
final class RecordingController {
    private let recordingManager = RecordingManager()
    private let overlay: RecordingOverlaying?
    private var isRecording = false
    private var isProcessing = false
    private var processingCancel: (() -> Void)?
    private let outputPath: String?

    var onRecordingFinished: ((URL) -> Void)?
    var isRecordingActive: Bool { isRecording }

    init(overlay: RecordingOverlaying?, outputPath: String?) {
        self.outputPath = outputPath
        self.overlay = overlay
        overlay?.onCancel = { [weak self] in
            self?.cancel()
        }
    }

    func start() async -> Bool {
        let granted = await recordingManager.requestPermission()
        guard granted else {
            fputs("Microphone permission required. Allow microphone access in System Settings.\n", stderr)
            return false
        }

        do {
            _ = try recordingManager.startRecording(outputPath: outputPath)
            isRecording = true
            overlay?.showRecording()
            return true
        } catch {
            fputs("Failed to start recording: \(error)\n", stderr)
            return false
        }
    }

    func stop() {
        guard isRecording else { return }
        isRecording = false
        let url = recordingManager.stopRecording()
        overlay?.hide()
        if let url {
            onRecordingFinished?(url)
        } else {
            fputs("No recording file was produced.\n", stderr)
        }
    }

    func stopAndShowProcessing(onCancel: (() -> Void)? = nil) -> URL? {
        guard isRecording else { return nil }
        isRecording = false
        let url = recordingManager.stopRecording()
        if url != nil {
            isProcessing = true
            processingCancel = onCancel
            overlay?.showProcessing()
        } else {
            overlay?.hide()
            fputs("No recording file was produced.\n", stderr)
        }
        return url
    }

    func setProcessingCancelHandler(_ handler: (() -> Void)?) {
        guard isProcessing else { return }
        processingCancel = handler
    }

    func hideOverlay() {
        isProcessing = false
        processingCancel = nil
        overlay?.hide()
    }

    func toggle() {
        if isRecording {
            stop()
        } else {
            Task { @MainActor in
                _ = await start()
            }
        }
    }

    func cancel() {
        if isProcessing {
            let cancel = processingCancel
            isProcessing = false
            processingCancel = nil
            cancel?()
            overlay?.hide()
            return
        }
        if isRecording {
            isRecording = false
            _ = recordingManager.stopRecording()
            overlay?.hide()
        }
    }
}
