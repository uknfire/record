import Foundation

enum ExecHook {
    static func run(commandTemplate: String, fileURL: URL) -> Bool {
        let quotedPath = shellQuote(fileURL.path)
        let command: String
        if commandTemplate.contains("{}") {
            command = commandTemplate.replacingOccurrences(of: "{}", with: quotedPath)
        } else {
            command = "\(commandTemplate) \(quotedPath)"
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", command]

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            fputs("Failed to launch exec: \(error)\n", stderr)
            return false
        }

        if process.terminationStatus != 0 {
            fputs("Exec failed with exit code: \(process.terminationStatus)\n", stderr)
            return false
        }

        return true
    }

    static func start(commandTemplate: String, fileURL: URL) -> Process? {
        let quotedPath = shellQuote(fileURL.path)
        let command: String
        if commandTemplate.contains("{}") {
            command = commandTemplate.replacingOccurrences(of: "{}", with: quotedPath)
        } else {
            command = "\(commandTemplate) \(quotedPath)"
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", command]

        do {
            try process.run()
        } catch {
            fputs("Failed to launch exec: \(error)\n", stderr)
            return nil
        }

        return process
    }

    static func wait(_ process: Process) -> Bool {
        process.waitUntilExit()
        if process.terminationStatus != 0 {
            fputs("Exec failed with exit code: \(process.terminationStatus)\n", stderr)
            return false
        }
        return true
    }

    private static func shellQuote(_ value: String) -> String {
        if value.isEmpty {
            return "''"
        }
        let escaped = value.replacingOccurrences(of: "'", with: "'\"'\"'")
        return "'\(escaped)'"
    }
}
