import Foundation
import AppKit

final class HotkeyManager {
    private let hotkeyType: String
    private let onToggle: @MainActor @Sendable () -> Void
    private let onCancel: (@MainActor @Sendable () -> Void)?
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var runLoop: CFRunLoop?
    private var rightOptionDown = false

    init(
        hotkeyType: String,
        onToggle: @escaping @MainActor @Sendable () -> Void,
        onCancel: (@MainActor @Sendable () -> Void)? = nil
    ) {
        self.hotkeyType = hotkeyType
        self.onToggle = onToggle
        self.onCancel = onCancel
    }

    func start() {
        let mask = CGEventMask(
            (1 << CGEventType.flagsChanged.rawValue) | (1 << CGEventType.keyDown.rawValue)
        )
        let callback: CGEventTapCallBack = { proxy, type, event, refcon in
            guard let refcon = refcon else {
                return Unmanaged.passUnretained(event)
            }

            let manager = Unmanaged<HotkeyManager>.fromOpaque(refcon).takeUnretainedValue()
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
            switch type {
            case .flagsChanged:
                if manager.hotkeyType == "rightOption", keyCode == 61 { // right option
                    let isDown = event.flags.contains(.maskAlternate)
                    if isDown && !manager.rightOptionDown {
                        manager.rightOptionDown = true
                        let onToggle = manager.onToggle
                        Task { @MainActor in
                            onToggle()
                        }
                    } else if !isDown {
                        manager.rightOptionDown = false
                    }
                }
            case .keyDown:
                if keyCode == 53 {
                    let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
                    if !isRepeat, let onCancel = manager.onCancel {
                        Task { @MainActor in
                            onCancel()
                        }
                    }
                }
            default:
                break
            }

            return Unmanaged.passUnretained(event)
        }

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
        ) else {
            fputs("Failed to create event monitor.\n", stderr)
            return
        }

        eventTap = tap
        runLoop = CFRunLoopGetCurrent()
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)

        if let runLoopSource, let runLoop {
            CFRunLoopAddSource(runLoop, runLoopSource, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
        }
    }

    func stop(stopRunLoop: Bool = false) {
        guard let runLoop else { return }
        let runLoopSource = runLoopSource
        let eventTap = eventTap
        let cleanup = {
            if let runLoopSource {
                CFRunLoopRemoveSource(runLoop, runLoopSource, .commonModes)
            }
            if let eventTap {
                CGEvent.tapEnable(tap: eventTap, enable: false)
            }
            if stopRunLoop {
                CFRunLoopStop(runLoop)
            }
        }

        if CFRunLoopGetCurrent() === runLoop {
            cleanup()
        } else {
            CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue, cleanup)
            CFRunLoopWakeUp(runLoop)
        }

        self.runLoopSource = nil
        self.eventTap = nil
        self.runLoop = nil
    }
}
