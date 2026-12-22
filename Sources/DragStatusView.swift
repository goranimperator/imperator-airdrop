import Cocoa

class DropTargetView: NSView {
    weak var button: NSStatusBarButton?
    var onTogglePopover: (() -> Void)?
    var onClosePopover: (() -> Void)?
    /// Variables so that `make test` can count the calls instead of opening AirDrop.
    var openAirDrop: () -> Void = { AirDrop.openWindow() }
    var send: ([URL]) -> Bool = { AirDrop.send($0) }
    private var hoverTimer: Timer?
    /// The pasteboard of the drag that started `hoverTimer`. Kept on the view
    /// because the timer's block is `@Sendable` and `NSPasteboard` is not, so the
    /// block cannot capture it.
    private var hoverPasteboard: NSPasteboard?
    private var hasFiredAirDrop = false
    private var clickTimer: Timer?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL] + NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) })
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
            onClosePopover?()
            openAirDrop()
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

    /// What the icon takes: files, and promises of files, which the source writes only
    /// once they are dropped. The first class that fits an item reads it, so an item
    /// that is both counts as a file.
    private static let readableClasses: [AnyClass] = [NSURL.self, NSFilePromiseReceiver.self]
    private static let readingOptions: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]

    private func items(on pasteboard: NSPasteboard) -> (files: [URL], promises: [NSFilePromiseReceiver]) {
        let items = pasteboard.readObjects(forClasses: Self.readableClasses, options: Self.readingOptions) ?? []
        return (items.compactMap { $0 as? URL }, items.compactMap { $0 as? NSFilePromiseReceiver })
    }

    /// `.copy` makes macOS draw its own green + beside the pointer, the one Finder
    /// shows for a copy. `.generic` draws nothing: it is the answer for a source that
    /// offers no copy, and once the hover has opened AirDrop, so the + goes away then.
    private func dragOperation(for sender: NSDraggingInfo) -> NSDragOperation {
        !hasFiredAirDrop && sender.draggingSourceOperationMask.contains(.copy) ? .copy : .generic
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard sender.draggingPasteboard.canReadObject(
            forClasses: Self.readableClasses,
            options: Self.readingOptions
        ) else {
            return []
        }

        // Stops a timer left by an earlier drag, which would send these files too soon.
        endHover()
        onClosePopover?()
        button?.highlight(true)
        hasFiredAirDrop = false

        hoverPasteboard = sender.draggingPasteboard
        hoverTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: false) { [weak self] _ in
            // Scheduled from a drag event on the main thread, so it fires on the main run loop.
            MainActor.assumeIsolated { self?.sendWithoutDrop() }
        }

        return dragOperation(for: sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        dragOperation(for: sender)
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        endHover()
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        endHover()

        if hasFiredAirDrop { return true }

        let (files, promises) = items(on: sender.draggingPasteboard)
        guard promises.isEmpty else {
            receive(promises, with: files)
            return true
        }
        return !files.isEmpty && send(files)
    }

    private func endHover() {
        hoverTimer?.invalidate()
        hoverTimer = nil
        hoverPasteboard = nil
        button?.highlight(false)
    }

    /// The files have been held over the icon for a second.
    private func sendWithoutDrop() {
        guard let pasteboard = hoverPasteboard else { return }
        let (files, promises) = items(on: pasteboard)
        // Promised files wait for the drop: AppKit hands them over at no other time.
        guard promises.isEmpty, !files.isEmpty else { return }

        hasFiredAirDrop = true
        endHover()
        _ = send(files)
    }

    // MARK: - Promised files

    private static let promiseQueue = OperationQueue()

    /// Has the source write the files it promised, then sends them together with
    /// `files`, the part of the drop that was on disk already. Only a drop may call
    /// this: at any other time AppKit throws.
    private func receive(_ promises: [NSFilePromiseReceiver], with files: [URL]) {
        // A folder for this drop alone, so files with the same name in two drops stay
        // apart. macOS clears out its temporary folder by itself. If the folder cannot
        // be made, the source cannot write either, and the reader gets the error.
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "Imperator AirDrop/\(UUID().uuidString)", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let (arrivals, delivery) = AsyncThrowingStream.makeStream(of: URL.self)
        var expected = 0
        for promise in promises {
            promise.receivePromisedFiles(atDestination: folder, operationQueue: Self.promiseQueue, reader: Self.reader(for: delivery))
            // Older apps can promise several files as one item, named only after the call.
            expected += max(promise.fileNames.count, 1)
        }

        // Lit until the files are here. That takes a while when the source has to
        // download them first.
        button?.highlight(true)
        Task {
            do {
                var received = files
                for try await file in arrivals.prefix(expected) { received.append(file) }
                _ = send(received)
            } catch CocoaError.userCancelled {
                // Stopped by the user in the other app, so there is nothing to report.
            } catch {
                AirDrop.showAlert(
                    title: "Cannot Send via AirDrop",
                    message: "The app you dragged from did not deliver everything you dropped. Save it to a folder first, then drop it from there."
                )
            }
            button?.highlight(false)
        }
    }

    /// Made outside the main actor because AppKit calls the reader on `promiseQueue`:
    /// made inside it, the app would trap when the first file arrives.
    nonisolated private static func reader(
        for delivery: AsyncThrowingStream<URL, any Error>.Continuation
    ) -> (URL, (any Error)?) -> Void {
        { file, error in
            if let error {
                delivery.finish(throwing: error)
            } else {
                delivery.yield(file)
            }
        }
    }
}
