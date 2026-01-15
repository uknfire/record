import Foundation
import AVFoundation

@MainActor
final class RecordingManager: NSObject {
    private var recorder: AVAudioRecorder?
    private var recordingURL: URL?
    private let fixedMimeType = "audio/wav"

    func requestPermission() async -> Bool {
        await withCheckedContinuation { continuation in
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                continuation.resume(returning: granted)
            }
        }
    }

    func startRecording(outputPath: String? = nil) throws -> String {
        let resolved = resolveFormat()
        let url = try resolveOutputURL(fileExtension: resolved.fileExtension, outputPath: outputPath)
        let settings = resolved.settings

        recorder = try AVAudioRecorder(url: url, settings: settings)
        recorder?.prepareToRecord()
        recorder?.record()
        recordingURL = url
        return resolved.mimeType
    }

    func stopRecording() -> URL? {
        recorder?.stop()
        recorder = nil
        return recordingURL
    }

    private func resolveOutputURL(fileExtension: String, outputPath: String?) throws -> URL {
        if let outputPath {
            let expanded = (outputPath as NSString).expandingTildeInPath
            let baseURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            let url = URL(fileURLWithPath: expanded, relativeTo: baseURL).standardizedFileURL
            let directory = url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            return url
        }

        let fileName = "recording_\(Int(Date().timeIntervalSince1970)).\(fileExtension)"
        return FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
    }

    private func resolveFormat() -> (mimeType: String, fileExtension: String, settings: [String: Any]) {
        return (
            mimeType: fixedMimeType,
            fileExtension: "wav",
            settings: [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: 24_000,
                AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsFloatKey: false
            ]
        )
    }
}
