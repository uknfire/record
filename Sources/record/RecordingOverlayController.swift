import AppKit
import QuartzCore

@MainActor
final class RecordingOverlayController: RecordingOverlaying {
    private let panel: NSPanel
    private let contentView: NSView
    private let iconView: NSImageView
    private let statusLabel: NSTextField
    private let visualizerView: VisualizerView
    private let loadingDotsView: LoadingDotsView

    var onCancel: (() -> Void)?
    private var localEventMonitor: Any?
    private var globalEventMonitor: Any?

    // UI Constants
    private let bottomCardWidth: CGFloat = 280
    private let bottomCardHeight: CGFloat = 64
    private let bottomCardCornerRadius: CGFloat = 14
    private let bottomCardMinSideMargin: CGFloat = 24
    private let bottomCardMinBottomOffset: CGFloat = 80
    private let bottomCardRelativeBottomOffset: CGFloat = 0.18

    init() {
        // 1. Icon View (Left)
        iconView = NSImageView()
        iconView.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 16, weight: .bold)
        iconView.image = NSImage(systemSymbolName: "mic.fill", accessibilityDescription: nil)
        iconView.contentTintColor = NSColor(displayP3Red: 1.0, green: 0.27, blue: 0.27, alpha: 1.0)
        iconView.wantsLayer = true // Enable layer for animations
        iconView.translatesAutoresizingMaskIntoConstraints = false

        // 2. Status Label (Center)
        statusLabel = NSTextField(labelWithString: "Recording...")
        statusLabel.font = NSFont.systemFont(ofSize: 14, weight: .medium)
        statusLabel.textColor = NSColor.white.withAlphaComponent(0.9)
        statusLabel.alignment = .center
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        // 3. Visualizer View (Right)
        visualizerView = VisualizerView(frame: .zero)
        visualizerView.translatesAutoresizingMaskIntoConstraints = false

        // 4. Loading Dots View (Right - Loading State)
        loadingDotsView = LoadingDotsView(frame: .zero)
        loadingDotsView.translatesAutoresizingMaskIntoConstraints = false
        loadingDotsView.isHidden = true

        // 5. Content Container
        contentView = NSView()
        contentView.wantsLayer = true
        if let layer = contentView.layer {
            layer.backgroundColor = NSColor.black.withAlphaComponent(0.88).cgColor
            layer.borderColor = NSColor.white.withAlphaComponent(0.12).cgColor
            layer.borderWidth = 1
            // Corner radius will be dynamic based on layout
            layer.cornerCurve = .continuous
        }

        contentView.addSubview(iconView)
        contentView.addSubview(statusLabel)
        contentView.addSubview(visualizerView)
        contentView.addSubview(loadingDotsView)

        // 6. Setup Constraints (Relative to container edges)
        // Icon on the far left
        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 18),
            iconView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 22),
            iconView.heightAnchor.constraint(equalToConstant: 22)
        ])

        // Status label in the center
        NSLayoutConstraint.activate([
            statusLabel.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            statusLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor)
        ])

        // Visualizer on the far right
        NSLayoutConstraint.activate([
            visualizerView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -18),
            visualizerView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            visualizerView.widthAnchor.constraint(equalToConstant: 32),
            visualizerView.heightAnchor.constraint(equalToConstant: 18)
        ])

        // Loading dots on the far right (same spot as visualizer)
        NSLayoutConstraint.activate([
            loadingDotsView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -18),
            loadingDotsView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            loadingDotsView.widthAnchor.constraint(equalToConstant: 32),
            loadingDotsView.heightAnchor.constraint(equalToConstant: 10)
        ])

        // 6. Panel Configuration
        panel = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .screenSaver // High level to sit above menu bar/wallpaper
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false // Blend with notch
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = contentView
        panel.isReleasedWhenClosed = false

        setRecordingAppearance()
    }

    func showRecording() {
        setRecordingAppearance()
        updateLayoutAndShow()
        startMonitoringEscape()
    }

    func showProcessing() {
        setProcessingAppearance()
        updateLayoutAndShow()
        startMonitoringEscape()
    }

    func hide() {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.25
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            // Fade out and slide down slightly
            panel.animator().alphaValue = 0
            let currentFrame = panel.frame
            let targetFrame = currentFrame.offsetBy(dx: 0, dy: -10)
            panel.animator().setFrame(targetFrame, display: true)
        } completionHandler: {
            Task { @MainActor in
                self.panel.orderOut(nil)
                self.visualizerView.stopAnimation()
                self.stopMonitoringEscape()
                // Reset frame for next show (optional, but good practice)
                // We calculate frame on show anyway.
            }
        }
    }

    private func startMonitoringEscape() {
        stopMonitoringEscape()

        // Monitor local events (when app is active)
        localEventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { // Escape
                self?.onCancel?()
                return nil // Consume event
            }
            return event
        }

        // Monitor global events (when app is inactive)
        globalEventMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 {
                self?.onCancel?()
            }
        }
    }

    private func stopMonitoringEscape() {
        if let monitor = localEventMonitor {
            NSEvent.removeMonitor(monitor)
            localEventMonitor = nil
        }
        if let monitor = globalEventMonitor {
            NSEvent.removeMonitor(monitor)
            globalEventMonitor = nil
        }
    }

    // MARK: - Layout Logic

    private func updateLayoutAndShow() {
        updateLayoutAndShowBottomCard()
    }

    // MARK: - Bottom Card Layout
    private func updateLayoutAndShowBottomCard() {
        guard let screen = NSScreen.main else { return }

        let visibleFrame = screen.visibleFrame
        let width = min(bottomCardWidth, visibleFrame.width - bottomCardMinSideMargin * 2)
        let height = bottomCardHeight
        let x = visibleFrame.midX - (width / 2)
        let yOffset = max(bottomCardMinBottomOffset, visibleFrame.height * bottomCardRelativeBottomOffset)
        let y = visibleFrame.minY + yOffset

        let newFrame = NSRect(x: x, y: y, width: width, height: height)

        contentView.frame = NSRect(origin: .zero, size: newFrame.size)
        contentView.layer?.cornerRadius = bottomCardCornerRadius

        let isFirstShow = !panel.isVisible

        if isFirstShow {
            // Prepare for entry animation: start slightly lower and transparent
            let startFrame = newFrame.offsetBy(dx: 0, dy: -15)
            panel.setFrame(startFrame, display: false)
            panel.alphaValue = 0
            panel.orderFront(nil)

            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.35
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1, 0.3, 1) // Soft ease-out
                panel.animator().alphaValue = 1.0
                panel.animator().setFrame(newFrame, display: true)
            }
        } else {
            // Already visible, just update frame if needed (e.g. screen change)
            if panel.frame != newFrame {
                panel.animator().setFrame(newFrame, display: true)
            }
            panel.alphaValue = 1.0
            panel.orderFront(nil)
        }
    }

    private func setRecordingAppearance() {
        iconView.image = NSImage(systemSymbolName: "mic.fill", accessibilityDescription: nil)
        iconView.contentTintColor = NSColor(displayP3Red: 1.0, green: 0.27, blue: 0.27, alpha: 1.0)

        statusLabel.stringValue = "Recording..."
        statusLabel.textColor = NSColor.white.withAlphaComponent(0.9)

        loadingDotsView.isHidden = true
        loadingDotsView.stopAnimation()

        visualizerView.isHidden = false
        visualizerView.startAnimation()
    }

    private func setProcessingAppearance() {
        iconView.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)
        iconView.contentTintColor = NSColor.systemBlue
        iconView.layer?.removeAllAnimations()

        statusLabel.stringValue = "Processing..."
        statusLabel.textColor = NSColor.white.withAlphaComponent(0.85)

        visualizerView.isHidden = true
        visualizerView.stopAnimation()

        loadingDotsView.isHidden = false
        loadingDotsView.startAnimation()
    }
}

// MARK: - Visualizer View
@MainActor
private class VisualizerView: NSView {
    private var bars: [CALayer] = []
    private var isAnimating = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        setupBars()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupBars() {
        self.wantsLayer = true
        let barCount = 5
        let width: CGFloat = 3

        for _ in 0..<barCount {
            let bar = CALayer()
            bar.backgroundColor = NSColor.white.cgColor // Pure white for high contrast
            bar.cornerRadius = width / 2
            bar.cornerCurve = .continuous
            layer?.addSublayer(bar)
            bars.append(bar)
        }
    }

    override func layout() {
        super.layout()
        let barCount = bars.count
        let spacing: CGFloat = 2.5
        let width: CGFloat = 3
        let totalW = CGFloat(barCount) * width + CGFloat(barCount - 1) * spacing

        let startX = (bounds.width - totalW) / 2

        for (i, bar) in bars.enumerated() {
            let h: CGFloat = 4
            let x = startX + CGFloat(i) * (width + spacing)
            let y = (bounds.height - h) / 2
            bar.frame = CGRect(x: x, y: y, width: width, height: h)
        }
    }

    func startAnimation() {
        guard !isAnimating else { return }
        isAnimating = true

        for (i, bar) in bars.enumerated() {
            let animation = CAKeyframeAnimation(keyPath: "bounds.size.height")

            // Create a more organic "wave" feel with different intensities
            // Outer bars are quieter, middle bars are louder
            let isOuter = (i == 0 || i == 4)
            let isMiddle = (i == 2)

            let minH: CGFloat = 4
            let maxH: CGFloat = isMiddle ? 15 : (isOuter ? 9 : 12)

            // Generate random keyframes
            var values: [CGFloat] = [minH]
            for _ in 0..<4 {
                values.append(CGFloat.random(in: minH...maxH))
            }
            values.append(minH)

            animation.values = values
            animation.keyTimes = values.indices.map { NSNumber(value: Double($0) / Double(values.count - 1)) }

            // Randomize duration for less mechanical feel
            animation.duration = Double.random(in: 0.4...0.7)
            animation.repeatCount = .infinity
            animation.autoreverses = true
            animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)

            // Stagger start times slightly to break uniformity
             animation.beginTime = CACurrentMediaTime() + Double.random(in: 0.0...0.2)

            bar.add(animation, forKey: "barHeight")
        }
    }

    func stopAnimation() {
        isAnimating = false
        bars.forEach { $0.removeAllAnimations() }
    }
}

// MARK: - Loading Dots View
@MainActor
private class LoadingDotsView: NSView {
    private var dots: [CALayer] = []
    private var isAnimating = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        setupDots()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupDots() {
        self.wantsLayer = true
        let dotCount = 3
        let size: CGFloat = 6

        for _ in 0..<dotCount {
            let dot = CALayer()
            dot.backgroundColor = NSColor.systemBlue.cgColor
            dot.cornerRadius = size / 2
            dot.cornerCurve = .continuous
            layer?.addSublayer(dot)
            dots.append(dot)
        }
    }

    override func layout() {
        super.layout()
        let dotCount = dots.count
        let spacing: CGFloat = 4
        let size: CGFloat = 6
        let totalW = CGFloat(dotCount) * size + CGFloat(dotCount - 1) * spacing

        let startX = (bounds.width - totalW) / 2

        for (i, dot) in dots.enumerated() {
            let x = startX + CGFloat(i) * (size + spacing)
            let y = (bounds.height - size) / 2
            dot.frame = CGRect(x: x, y: y, width: size, height: size)
        }
    }

    func startAnimation() {
        guard !isAnimating else { return }
        isAnimating = true

        for (i, dot) in dots.enumerated() {
            // Scale animation (pulse effect)
            let scaleAnim = CAKeyframeAnimation(keyPath: "transform.scale")
            scaleAnim.values = [1.0, 1.4, 1.0]
            scaleAnim.keyTimes = [0, 0.5, 1]
            scaleAnim.duration = 0.6
            scaleAnim.repeatCount = .infinity
            scaleAnim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            scaleAnim.beginTime = CACurrentMediaTime() + Double(i) * 0.15

            // Opacity animation (fade effect)
            let opacityAnim = CAKeyframeAnimation(keyPath: "opacity")
            opacityAnim.values = [0.5, 1.0, 0.5]
            opacityAnim.keyTimes = [0, 0.5, 1]
            opacityAnim.duration = 0.6
            opacityAnim.repeatCount = .infinity
            opacityAnim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            opacityAnim.beginTime = CACurrentMediaTime() + Double(i) * 0.15

            dot.add(scaleAnim, forKey: "dotScale")
            dot.add(opacityAnim, forKey: "dotOpacity")
        }
    }

    func stopAnimation() {
        isAnimating = false
        dots.forEach { $0.removeAllAnimations() }
    }
}
