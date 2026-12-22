import Cocoa

class DropTargetView: NSView {
    weak var button: NSStatusBarButton?
    var onTogglePopover: (() -> Void)?
    var onClosePopover: (() -> Void)?
    private var hoverTimer: Timer?
    /// The pasteboard of the drag that started `hoverTimer`. Kept on the view
    /// because the timer's block is `@Sendable` and `NSPasteboard` is not, so the
    /// block cannot capture it.
    private var hoverPasteboard: NSPasteboard?
    private var hasFiredAirDrop = false
    private var clickTimer: Timer?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // The app's own double-click window. Deliberately not
    // NSEvent.doubleClickInterval: that is a user setting (1.8s on the
    // author's machine), and a single click has to wait out the whole window
    // before the panel may open.
    private static let doubleClickWindow: TimeInterval = 0.5
    private var lastClickTime: TimeInterval?

    override func mouseDown(with event: NSEvent) {
        // Double click is detected from the timestamps, never from
        // event.clickCount. On macOS 27 a status item receives every click with
        // a clickCount of 1, so a check for 2 never matches and double click
        // silently degrades into two single clicks.
        if let last = lastClickTime,
           event.timestamp - last <= Self.doubleClickWindow {
            cancelPendingClick()
            openAirDropInFinder()
            return
        }

        lastClickTime = event.timestamp
        // Cancel any pending timer first. Assigning over the property drops the
        // old timer without invalidating it, so two slow clicks used to fire
        // two timers and toggle the panel open and straight back shut.
        clickTimer?.invalidate()
        clickTimer = Timer.scheduledTimer(withTimeInterval: Self.doubleClickWindow,
                                          repeats: false) { [weak self] _ in
            // Scheduled from a mouse event on the main thread, so the timer fires on
            // the main run loop. A Task would add a run loop turn to the click window.
            MainActor.assumeIsolated { self?.showMenu() }
        }
    }

    private func openAirDropInFinder() {
        onClosePopover?()
        NSWorkspace.shared.open(URL(filePath: "/System/Library/CoreServices/Finder.app/Contents/Applications/AirDrop.app", directoryHint: .checkFileSystem))
    }

    override func rightMouseDown(with event: NSEvent) {
        // A left click still waiting out its double-click window would toggle the
        // panel this click opens straight back shut.
        cancelPendingClick()
        showMenu()
    }

    private func cancelPendingClick() {
        clickTimer?.invalidate()
        clickTimer = nil
        lastClickTime = nil
    }

    private func showMenu() {
        onTogglePopover?()
    }

    // MARK: - Drag and Drop

    /// `.copy` makes macOS draw its own green + beside the pointer, the one Finder
    /// shows for a copy. `.generic` draws nothing: it is the answer for a source that
    /// offers no copy, and once the hover has opened AirDrop, so the + goes away then.
    private func dragOperation(for sender: NSDraggingInfo) -> NSDragOperation {
        !hasFiredAirDrop && sender.draggingSourceOperationMask.contains(.copy) ? .copy : .generic
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard sender.draggingPasteboard.canReadObject(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) else {
            return []
        }

        onClosePopover?()
        button?.highlight(true)
        hasFiredAirDrop = false

        hoverPasteboard = sender.draggingPasteboard
        // One timer at a time, as in mouseDown: a second one would open AirDrop twice.
        cancelTimer()
        hoverTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: false) { [weak self] _ in
            // Scheduled from a drag event on the main thread, so it fires on the main run loop.
            MainActor.assumeIsolated {
                guard let self, let pasteboard = self.hoverPasteboard else { return }
                self.triggerAirDrop(from: pasteboard)
            }
        }

        return dragOperation(for: sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        dragOperation(for: sender)
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        cancelTimer()
        button?.highlight(false)
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        true
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        cancelTimer()
        button?.highlight(false)

        if hasFiredAirDrop { return true }

        guard let urls = sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL], !urls.isEmpty else {
            return false
        }

        return sendViaAirDrop(urls: urls)
    }

    // MARK: - AirDrop

    private func triggerAirDrop(from pasteboard: NSPasteboard) {
        guard let urls = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL], !urls.isEmpty else {
            return
        }

        hasFiredAirDrop = true
        button?.highlight(false)
        sendViaAirDrop(urls: urls)
    }

    @discardableResult
    private func sendViaAirDrop(urls: [URL]) -> Bool {
        guard let airdrop = NSSharingService(named: .sendViaAirDrop) else {
            showAlert(
                title: "AirDrop Unavailable",
                message: "Make sure Bluetooth and Wi-Fi are enabled."
            )
            return false
        }

        guard airdrop.canPerform(withItems: urls) else {
            showAlert(
                title: "Cannot Send via AirDrop",
                message: "Make sure AirDrop is enabled in System Settings."
            )
            return false
        }

        airdrop.perform(withItems: urls)
        return true
    }

    private func cancelTimer() {
        hoverTimer?.invalidate()
        hoverTimer = nil
    }

    private func showAlert(title: String, message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.runModal()
    }
}
