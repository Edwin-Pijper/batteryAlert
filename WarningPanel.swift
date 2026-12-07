// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Edwin Pijper. Part of this project; see the LICENSE file.

import Cocoa

/// The low-battery popup. It is a normal (non-modal) floating window, so the menu bar menu,
/// the Preferences window and the Help window stay usable while the popup is on screen.
final class WarningPanel: NSObject, NSWindowDelegate {

    /// Called once when the popup is closed. `byUser` is true for the Close button / close box,
    /// false when the app closed it (battery above the warning level again).
    var onClose: ((_ byUser: Bool) -> Void)?
    /// Called when the "sound alarm" checkbox in the popup is changed.
    var onSoundToggle: ((_ on: Bool) -> Void)?
    /// The popup of "Test warning": the app never closes it automatically.
    var isTest = false

    let checkbox: NSButton
    private let panel: NSPanel
    private let iconView = NSImageView()
    private let titleLabel: NSTextField
    private let bodyLabel: NSTextField
    private let root = NSStackView()
    private var finished = false

    /// Text that the sound alarm reads aloud.
    var spokenText: String { "\(titleLabel.stringValue). \(bodyLabel.stringValue)" }

    init(title: String, body: String, icon: NSImage?, closeTitle: String, soundTitle: String, soundOn: Bool) {
        let panelWidth: CGFloat = 460
        let iconWidth = max(48, icon?.size.width ?? 64)
        let iconHeight = max(32, icon?.size.height ?? 64)
        let textWidth = panelWidth - 48 - iconWidth - 16

        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: panelWidth, height: 200),
                        styleMask: [.titled, .closable], backing: .buffered, defer: false)
        titleLabel = NSTextField(wrappingLabelWithString: title)
        bodyLabel = NSTextField(wrappingLabelWithString: body)
        checkbox = NSButton(checkboxWithTitle: soundTitle, target: nil, action: nil)
        super.init()

        // Texts
        titleLabel.font = .boldSystemFont(ofSize: 15)
        bodyLabel.font = .systemFont(ofSize: 13)
        for label in [titleLabel, bodyLabel] {
            label.preferredMaxLayoutWidth = textWidth
            label.translatesAutoresizingMaskIntoConstraints = false
            label.widthAnchor.constraint(equalToConstant: textWidth).isActive = true
        }

        // Picture
        iconView.image = icon
        iconView.imageScaling = .scaleProportionallyDown
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.widthAnchor.constraint(equalToConstant: iconWidth).isActive = true
        iconView.heightAnchor.constraint(equalToConstant: iconHeight).isActive = true

        // Sound alarm checkbox (same setting as the menu item)
        checkbox.state = soundOn ? .on : .off
        checkbox.target = self
        checkbox.action = #selector(soundToggled)

        let textStack = NSStackView(views: [titleLabel, bodyLabel, checkbox])
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 8

        let top = NSStackView(views: [iconView, textStack])
        top.orientation = .horizontal
        top.alignment = .top
        top.spacing = 16

        // Close button, on the right
        let closeButton = NSButton(title: closeTitle, target: self, action: #selector(closeTapped))
        closeButton.keyEquivalent = "\r"
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let buttonRow = NSStackView(views: [spacer, closeButton])
        buttonRow.orientation = .horizontal
        buttonRow.translatesAutoresizingMaskIntoConstraints = false
        buttonRow.widthAnchor.constraint(equalToConstant: panelWidth - 48).isActive = true

        root.orientation = .vertical
        root.addArrangedSubview(top)
        root.addArrangedSubview(buttonRow)
        root.alignment = .leading
        root.spacing = 16
        root.edgeInsets = NSEdgeInsets(top: 20, left: 24, bottom: 18, right: 24)

        // Window
        panel.title = Bundle.main.infoDictionary?["CFBundleName"] as? String ?? ""
        panel.contentView = root
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.delegate = self
        root.layoutSubtreeIfNeeded()
        panel.setContentSize(root.fittingSize)
        moveToTopRight()
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    /// Updates the text and picture of the open popup (battery level changed).
    func update(title: String, body: String, icon: NSImage?) {
        titleLabel.stringValue = title
        bodyLabel.stringValue = body
        if let icon = icon { iconView.image = icon }

        // Window height follows the text; keep the top edge where it is
        root.layoutSubtreeIfNeeded()
        let oldTop = panel.frame.maxY
        panel.setContentSize(root.fittingSize)
        var frame = panel.frame
        frame.origin.y = oldTop - frame.height
        panel.setFrame(frame, display: true)
    }

    /// The app closes the popup (battery above the warning level again).
    func closeProgrammatically() {
        finish(byUser: false, closeWindow: true)
    }

    // MARK: Private

    /// Top-right corner of the screen: the Preferences window (centred) is not covered by the popup.
    private func moveToTopRight() {
        guard let screen = NSScreen.main else { panel.center(); return }
        let area = screen.visibleFrame
        let size = panel.frame.size
        panel.setFrameOrigin(NSPoint(x: area.maxX - size.width - 24, y: area.maxY - size.height - 24))
    }

    @objc private func soundToggled() {
        onSoundToggle?(checkbox.state == .on)
    }

    @objc private func closeTapped() {
        finish(byUser: true, closeWindow: true)
    }

    /// Close box of the window.
    func windowWillClose(_ notification: Notification) {
        finish(byUser: true, closeWindow: false)
    }

    private func finish(byUser: Bool, closeWindow: Bool) {
        guard !finished else { return }
        finished = true
        if closeWindow { panel.close() }
        onClose?(byUser)
    }
}
