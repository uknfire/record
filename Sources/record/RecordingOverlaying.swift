import Foundation

@MainActor
protocol RecordingOverlaying: AnyObject {
    var onCancel: (() -> Void)? { get set }
    func showRecording()
    func showProcessing()
    func hide()
}
