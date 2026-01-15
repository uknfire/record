import Foundation
import AVFoundation

final class AudioStreamRecorder {
    private let engine = AVAudioEngine()
    private var isRunning = false
    private let outputFormat: AVAudioFormat
    private let outputHandles: [FileHandle]
    private var converter: AVAudioConverter?

    init(outputHandles: [FileHandle] = [.standardOutput]) {
        self.outputHandles = outputHandles
        outputFormat = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: 24_000,
            channels: 1,
            interleaved: true
        )!
    }

    func start() throws {
        guard !isRunning else { return }
        isRunning = true

        let inputNode = engine.inputNode
        let inputFormat = inputNode.outputFormat(forBus: 0)
        converter = AVAudioConverter(from: inputFormat, to: outputFormat)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { buffer, _ in
            self.convertAndWrite(buffer)
        }

        engine.prepare()
        try engine.start()
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        converter = nil
    }

    private func convertAndWrite(_ buffer: AVAudioPCMBuffer) {
        guard let converter else { return }
        let ratio = outputFormat.sampleRate / buffer.format.sampleRate
        let outputCapacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 1
        guard let outBuffer = AVAudioPCMBuffer(
            pcmFormat: outputFormat,
            frameCapacity: outputCapacity
        ) else { return }

        let state = ConverterInputState(buffer: buffer)
        let inputBlock: AVAudioConverterInputBlock = { _, outStatus in
            if state.didProvideInput {
                outStatus.pointee = .noDataNow
                return nil
            }
            state.didProvideInput = true
            outStatus.pointee = .haveData
            return state.buffer
        }

        var error: NSError?
        converter.convert(to: outBuffer, error: &error, withInputFrom: inputBlock)
        if error != nil { return }

        let audioBuffer = outBuffer.audioBufferList.pointee.mBuffers
        guard let mData = audioBuffer.mData else { return }
        let size = Int(audioBuffer.mDataByteSize)
        guard size > 0 else { return }

        let data = Data(bytes: mData, count: size)
        for handle in outputHandles {
            handle.write(data)
        }
    }

    private final class ConverterInputState: @unchecked Sendable {
        let buffer: AVAudioPCMBuffer
        var didProvideInput = false

        init(buffer: AVAudioPCMBuffer) {
            self.buffer = buffer
        }
    }
}
