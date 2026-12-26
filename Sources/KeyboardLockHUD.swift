import AppKit

/// A short notice near the top of the screen that the mouse dictation button
/// is blocked, and what to do about it. Never takes focus or clicks.
@MainActor
final class KeyboardLockHUD {
    private static let visibleFor: TimeInterval = 8

    private let panel: NSPanel
    private let titleLabel = NSTextField(labelWithString: "")
    private let bodyLabel = NSTextField(wrappingLabelWithString: "")
    private var hideWorkItem: DispatchWorkItem?

    init() {
        panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 380, height: 96),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .modalPanel
        panel.collectionBehavior = [.fullScreenAuxiliary, .transient, .moveToActiveSpace]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false

        let content = NSView(frame: panel.contentView?.bounds ?? .zero)
        content.autoresizingMask = [.width, .height]
        content.wantsLayer = true
        content.layer?.backgroundColor = NSColor(calibratedWhite: 0.08, alpha: 0.94).cgColor
        content.layer?.borderColor = NSColor(calibratedWhite: 1, alpha: 0.08).cgColor
        content.layer?.borderWidth = 1
        content.layer?.cornerRadius = 18
        content.layer?.masksToBounds = true
        panel.contentView = content

        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        titleLabel.textColor = .white
        bodyLabel.font = .systemFont(ofSize: 13)
        bodyLabel.textColor = NSColor(calibratedWhite: 1, alpha: 0.86)
        for label in [titleLabel, bodyLabel] {
            label.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(label)
        }

        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: content.topAnchor, constant: 18),
            titleLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            titleLabel.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            bodyLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 6),
            bodyLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            bodyLabel.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
        ])
    }

    func show(lockingApp: String) {
        show(title: "Mouse dictation is blocked", message: "\(lockingApp) has a password box selected. Click somewhere else in \(lockingApp), then hold the button again.")
    }

    func show(title: String, message: String) {
        titleLabel.stringValue = title
        bodyLabel.stringValue = message
        if let screen = NSScreen.main ?? NSScreen.screens.first {
            let visible = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(
                x: visible.midX - panel.frame.width / 2,
                y: visible.maxY - panel.frame.height - 84
            ))
        }
        panel.alphaValue = 1
        panel.orderFrontRegardless()

        hideWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.hide()
        }
        hideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.visibleFor, execute: work)
    }

    func hide() {
        hideWorkItem?.cancel()
        hideWorkItem = nil
        panel.orderOut(nil)
    }
}
