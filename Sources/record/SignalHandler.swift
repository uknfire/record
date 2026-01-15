import Foundation
import Darwin

final class SignalHandler {
    private var sources: [DispatchSourceSignal] = []
    private var handler: (() -> Void)?

    func start(handler: @escaping () -> Void) {
        self.handler = handler
        [SIGINT, SIGTERM].forEach { signalValue in
            signal(signalValue, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: signalValue, queue: .main)
            source.setEventHandler { [weak self] in
                self?.handleSignal()
            }
            source.resume()
            sources.append(source)
        }
    }

    func cancel() {
        sources.forEach { $0.cancel() }
        sources.removeAll()
        handler = nil
    }

    private func handleSignal() {
        guard let handler else { return }
        self.handler = nil
        handler()
    }
}
