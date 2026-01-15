import Foundation
import AppKit

@MainActor
@main
struct RecorderCLI {
    static func main() async {
        let arguments = CommandLine.arguments
        if arguments.contains("-h") || arguments.contains("--help") {
            printUsage()
            return
        }

        guard let options = parseOptions(from: arguments) else {
            printUsage()
            exit(1)
        }

        if options.mode == .daemon && options.headless {
            fputs("daemon mode does not support --headless.\n", stderr)
            printUsage()
            exit(1)
        }
        if options.mode == .daemon && options.stdout {
            fputs("daemon mode does not support --stdout.\n", stderr)
            printUsage()
            exit(1)
        }
        if options.mode == .daemon && options.outputPath != nil {
            fputs("daemon mode does not support an output path argument.\n", stderr)
            printUsage()
            exit(1)
        }
        if options.stdout && options.outputPath != nil {
            fputs("--stdout cannot be used together with an output path argument.\n", stderr)
            printUsage()
            exit(1)
        }
        switch options.mode {
        case .daemon:
            runDaemon(hotkeyType: options.hotkeyType, execCommand: options.execCommand)
        case .oneShot:
            if options.headless {
                await runHeadless(
                    outputToStdout: options.stdout,
                    outputPath: options.outputPath,
                    execCommand: options.execCommand,
                    hotkeyType: options.hotkeyType
                )
            } else {
                await runOneShot(
                    outputPath: options.outputPath,
                    execCommand: options.execCommand,
                    hotkeyType: options.hotkeyType
                )
            }
        }
    }

    private static func runHeadless(
        outputToStdout: Bool,
        outputPath: String?,
        execCommand: String?,
        hotkeyType: String
    ) async {
        let recordingManager = RecordingManager()
        let granted = await recordingManager.requestPermission()
        guard granted else {
            fputs("Microphone permission required. Allow Terminal access in System Settings.\n", stderr)
            exit(1)
        }

        let signalHandler = SignalHandler()
        var execProcess: Process?
        var execStdin: FileHandle?
        let streamRecorder: AudioStreamRecorder
        if outputToStdout, let execCommand {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = ["-c", execCommand]
            let pipe = Pipe()
            process.standardInput = pipe
            do {
                try process.run()
            } catch {
                fputs("Failed to launch exec: \(error)\n", stderr)
                exit(1)
            }
            execProcess = process
            execStdin = pipe.fileHandleForWriting
            streamRecorder = AudioStreamRecorder(
                outputHandles: [.standardOutput, pipe.fileHandleForWriting]
            )
        } else {
            streamRecorder = AudioStreamRecorder()
        }
        var hotkeyManager: HotkeyManager?
        var didStop = false
        func stopAndReport(exitAfter: Bool) {
            guard !didStop else { return }
            didStop = true
            hotkeyManager?.stop(stopRunLoop: true)

            if outputToStdout {
                streamRecorder.stop()
                if let execStdin {
                    try? execStdin.close()
                }
                if let execProcess {
                    execProcess.waitUntilExit()
                    if execProcess.terminationStatus != 0 {
                        exit(1)
                    }
                }
                if exitAfter {
                    exit(0)
                }
                return
            }

            if let url = recordingManager.stopRecording() {
                print(url.path)
                if let execCommand {
                    if !ExecHook.run(commandTemplate: execCommand, fileURL: url) {
                        exit(1)
                    }
                }
                if exitAfter {
                    exit(0)
                }
            } else {
                fputs("No recording file was produced.\n", stderr)
                exit(1)
            }
        }
        func cancelAndExit() {
            guard !didStop else { return }
            didStop = true
            hotkeyManager?.stop(stopRunLoop: true)

            if outputToStdout {
                streamRecorder.stop()
                if let execStdin {
                    try? execStdin.close()
                }
                execProcess?.terminate()
                exit(1)
            }

            if let url = recordingManager.stopRecording() {
                _ = try? FileManager.default.removeItem(at: url)
            }
            exit(1)
        }

        let manager = HotkeyManager(
            hotkeyType: hotkeyType,
            onToggle: {
                stopAndReport(exitAfter: true)
            },
            onCancel: {
                cancelAndExit()
            }
        )
        hotkeyManager = manager
        let runner = HotkeyThreadRunner(manager: manager)
        let hotkeyThread = Thread(target: runner, selector: #selector(HotkeyThreadRunner.run), object: nil)
        hotkeyThread.start()

        signalHandler.start {
            Task { @MainActor in
                stopAndReport(exitAfter: true)
            }
        }

        do {
            if outputToStdout {
                try streamRecorder.start()
                fputs("Recording started (stdout PCM s16le, 24kHz, mono). Press Enter to stop.\n", stderr)
                _ = readLine()
                stopAndReport(exitAfter: false)
                return
            }

            _ = try recordingManager.startRecording(outputPath: outputPath)
            fputs("Recording started. Press Enter to stop.\n", stderr)

            _ = readLine()

            stopAndReport(exitAfter: false)
        } catch {
            fputs("Failed to start recording: \(error)\n", stderr)
            exit(1)
        }
    }

    private static var uiDelegate: AppDelegate?

    private static func runDaemon(hotkeyType: String, execCommand: String?) {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)

        let delegate = AppDelegate(hotkeyType: hotkeyType, execCommand: execCommand)
        uiDelegate = delegate
        app.delegate = delegate

        app.run()
    }

    private static func runOneShot(
        outputPath: String?,
        execCommand: String?,
        hotkeyType: String
    ) async {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)

        let controller = RecordingController(overlay: RecordingOverlayController(), outputPath: outputPath)
        controller.onRecordingFinished = { url in
            print(url.path)
            if let execCommand {
                if !ExecHook.run(commandTemplate: execCommand, fileURL: url) {
                    exit(1)
                }
            }
        }

        let signalHandler = SignalHandler()
        signalHandler.start {
            Task { @MainActor in
                controller.stop()
                NSApp.terminate(nil)
            }
        }

        let hotkeyManager = HotkeyManager(
            hotkeyType: hotkeyType,
            onToggle: {
                guard controller.isRecordingActive else { return }
                let url = controller.stopAndShowProcessing()
                guard let url else {
                    NSApp.terminate(nil)
                    return
                }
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
                    NSApp.terminate(nil)
                }
            },
            onCancel: {
                controller.cancel()
                NSApp.terminate(nil)
            }
        )
        hotkeyManager.start()

        Task { @MainActor in
            let started = await controller.start()
            guard started else {
                NSApp.terminate(nil)
                return
            }
            fputs("Recording started. Press Enter to stop.\n", stderr)
            await waitForEnter()
            controller.stop()
            NSApp.terminate(nil)
        }

        app.run()
        hotkeyManager.stop()
    }

    private static func waitForEnter() async {
        await withCheckedContinuation { continuation in
            Task.detached {
                _ = readLine()
                continuation.resume()
            }
        }
    }

    private final class HotkeyThreadRunner: NSObject {
        private let manager: HotkeyManager

        init(manager: HotkeyManager) {
            self.manager = manager
        }

        @objc func run() {
            manager.start()
            RunLoop.current.run()
        }
    }

    private enum RunMode {
        case oneShot
        case daemon
    }

    private struct CLIOptions {
        var mode: RunMode = .oneShot
        var headless = false
        var stdout = false
        var hotkeyType = "rightOption"
        var outputPath: String?
        var execCommand: String?
    }

    private static func parseOptions(from arguments: [String]) -> CLIOptions? {
        var options = CLIOptions()
        var index = 1
        if index < arguments.count, arguments[index] == "daemon" {
            options.mode = .daemon
            index += 1
        }
        while index < arguments.count {
            let arg = arguments[index]
            switch arg {
            case "--headless":
                options.headless = true
            case "--stdout":
                options.stdout = true
                options.headless = true
            case "--exec":
                index += 1
                guard index < arguments.count else { return nil }
                guard options.execCommand == nil else { return nil }
                options.execCommand = arguments[index]
            case "--hotkey":
                index += 1
                guard index < arguments.count else { return nil }
                let value = arguments[index]
                guard value == "rightOption" else { return nil }
                options.hotkeyType = value
            default:
                if arg.hasPrefix("-") {
                    return nil
                }
                guard options.outputPath == nil else { return nil }
                options.outputPath = arg
            }
            index += 1
        }
        return options
    }

    private static func printUsage() {
        print(
            """
            Usage: record [daemon] [--headless] [--stdout] [--exec <cmd>] [--hotkey <type>] [<output-path>]
              (default)                     One-shot recording, press Enter to stop
              daemon                        Run in background, hotkey triggers recording
              --headless                    CLI-only recording, press Enter to stop
              --stdout                      Output PCM s16le to stdout (enables headless)
              --exec <cmd>                  Run command after recording (use {} for file path)
              --hotkey <type>               Hotkey type (currently only rightOption)
              <output-path>                 Output file path (defaults to temp directory)
              Esc                           Cancel recording in CLI modes
            """
        )
    }
}
