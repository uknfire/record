import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let hotkeyType: String
    private let execCommand: String?
    private var hotkeyManager: HotkeyManager?
    private var controller: RecordingController?

    init(hotkeyType: String, execCommand: String?) {
        self.hotkeyType = hotkeyType
        self.execCommand = execCommand
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let controller = RecordingController(overlay: RecordingOverlayController(), outputPath: nil)
        controller.onRecordingFinished = { [weak self] url in
            print(url.path)
            if let execCommand = self?.execCommand {
                _ = ExecHook.run(commandTemplate: execCommand, fileURL: url)
            }
        }

        let hotkeyManager = HotkeyManager(
            hotkeyType: hotkeyType,
            onToggle: { [weak controller, execCommand] in
                guard let controller else { return }
                if controller.isRecordingActive {
                    let url = controller.stopAndShowProcessing()
                    guard let url else { return }
                    let hasExec = execCommand != nil
                    let process: Process?
                    if let execCommand {
                        process = ExecHook.start(commandTemplate: execCommand, fileURL: url)
                        controller.setProcessingCancelHandler { process?.terminate() }
                    } else {
                        process = nil
                    }
                    Task { @MainActor in
                        let success = await Task.detached {
                            if let process {
                                return ExecHook.wait(process)
                            }
                            return !hasExec
                        }.value
                        if success {
                            controller.hideOverlay()
                        }
                    }
                } else {
                    Task { @MainActor in
                        _ = await controller.start()
                    }
                }
            },
            onCancel: { [weak controller] in
                controller?.cancel()
            }
        )

        self.controller = controller
        self.hotkeyManager = hotkeyManager
        hotkeyManager.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotkeyManager?.stop()
    }
}
