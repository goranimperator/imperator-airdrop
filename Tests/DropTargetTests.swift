import AppKit
import UniformTypeIdentifiers

/// The view over the menu bar icon, with counters in place of the panel and AirDrop.
final class TestTarget {
    let view = DropTargetView(frame: NSRect(x: 0, y: 0, width: 24, height: 24))
    var toggles = 0
    var closes = 0
    var opens = 0
    var sent: [[String]] = []

    init() {
        view.onTogglePopover = { [unowned self] in toggles += 1 }
        view.onClosePopover = { [unowned self] in closes += 1 }
        view.openAirDrop = { [unowned self] in opens += 1 }
        view.send = { [unowned self] files in
            sent.append(files.map(\.lastPathComponent))
            return true
        }
    }

    /// macOS 27 gives every click on a status item a clickCount of 1, double clicks included.
    func click(_ type: NSEvent.EventType = .leftMouseDown, stamped offset: TimeInterval = 0) {
        let event = NSEvent.mouseEvent(
            with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime + offset,
            windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        )!
        if type == .rightMouseDown {
            view.rightMouseDown(with: event)
        } else {
            view.mouseDown(with: event)
        }
    }
}

let clickTests: [@MainActor () async -> Void] = [
    {
        let target = TestTarget()
        target.click()
        await wait(0.3)
        expect(target.toggles, 0, "one click, inside the double-click window")
        await wait(0.4)
        expect(target.toggles, 1, "one click, after the window")
        expect(target.opens, 0, "one click opens no AirDrop window")
    },
    {
        let target = TestTarget()
        target.click()
        await wait(0.3)
        target.click()
        await wait(0.8)
        expect(target.opens, 1, "double click opens AirDrop")
        expect(target.toggles, 0, "double click never shows the panel")
        expect(target.closes, 1, "double click closes a panel that is open")
    },
    {
        let target = TestTarget()
        target.click()
        await wait(0.8)
        target.click()
        await wait(0.8)
        expect(target.toggles, 2, "two slow clicks open the panel and close it")
        expect(target.opens, 0, "two slow clicks are not a double click")
    },
    {
        // A busy Mac delivers the first click late, so it is still waiting when a second
        // one lands outside the window.
        let target = TestTarget()
        target.click()
        target.click(stamped: 0.6)
        await wait(0.8)
        expect(target.toggles, 1, "a slow second click replaces a first one still waiting")
        expect(target.opens, 0, "and is no double click")
    },
    {
        let target = TestTarget()
        target.click(.rightMouseDown)
        expect(target.toggles, 1, "right click shows the panel at once")
    },
    {
        let target = TestTarget()
        target.click()
        await wait(0.2)
        target.click(.rightMouseDown)
        await wait(0.8)
        expect(target.toggles, 1, "right click drops the left click before it")
    },
]

/// One drag, as AppKit describes it to the view under the pointer.
final class TestDrag: NSObject, NSDraggingInfo {
    let draggingPasteboard = NSPasteboard.withUniqueName()
    let draggingSourceOperationMask: NSDragOperation

    init(_ items: [any NSPasteboardWriting], offering mask: NSDragOperation = .every) {
        draggingSourceOperationMask = mask
        draggingPasteboard.clearContents()
        draggingPasteboard.writeObjects(items)
    }

    isolated deinit { draggingPasteboard.releaseGlobally() }

    // Nothing below matters to the view.
    let draggingDestinationWindow: NSWindow? = nil
    let draggingLocation = NSPoint.zero
    let draggedImageLocation = NSPoint.zero
    let draggedImage: NSImage? = nil
    let draggingSource: Any? = nil
    let draggingSequenceNumber = 1
    let springLoadingHighlight = NSSpringLoadingHighlight.none
    var draggingFormation = NSDraggingFormation.default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    func slideDraggedImage(to screenPoint: NSPoint) {}
    func resetSpringLoading() {}
    func enumerateDraggingItems(
        options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass],
        searchOptions: [NSPasteboard.ReadingOptionKey: Any],
        using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
    ) {}
}

let file = URL(filePath: #filePath).absoluteURL as NSURL
let folder = URL(filePath: #filePath).absoluteURL.deletingLastPathComponent() as NSURL

let dragTests: [@MainActor () async -> Void] = [
    {
        let target = TestTarget(), drag = TestDrag([file])
        expect(target.view.draggingEntered(drag), .copy, "a file over the icon shows the green +")
        expect(target.closes, 1, "a drag closes the panel")
        await wait(0.7)
        expect(target.sent, [], "a file held for less than a second is not sent")
        await wait(0.6)
        expect(target.sent, [["DropTargetTests.swift"]], "a file held for a second is sent")
        expect(target.view.draggingUpdated(drag), .generic, "the green + goes away once AirDrop is open")
        expect(target.view.performDragOperation(drag), true, "a drop after that is accepted")
        expect(target.sent.count, 1, "a drop after that sends nothing more")
    },
    {
        let target = TestTarget(), drag = TestDrag([file, folder])
        _ = target.view.draggingEntered(drag)
        await wait(0.3)
        expect(target.view.performDragOperation(drag), true, "a quick drop is accepted")
        await wait(1)
        expect(target.sent, [["DropTargetTests.swift", "Tests"]], "a quick drop sends its files once")
    },
    {
        let target = TestTarget(), drag = TestDrag([file])
        _ = target.view.draggingEntered(drag)
        await wait(0.3)
        target.view.draggingExited(drag)
        await wait(1)
        expect(target.sent, [], "a file dragged away again is not sent")
    },
    {
        let target = TestTarget(), drag = TestDrag([file])
        _ = target.view.draggingEntered(drag)
        await wait(0.5)
        _ = target.view.draggingEntered(drag)
        await wait(0.75)
        expect(target.sent, [], "a drag that enters again starts its second over")
        await wait(0.5)
        expect(target.sent.count, 1, "and is sent once")
    },
    {
        let target = TestTarget(), drag = TestDrag([file], offering: .generic)
        expect(target.view.draggingEntered(drag), .generic, "a source that offers no copy is still accepted")
        target.view.draggingExited(drag)
    },
    {
        let target = TestTarget(), text = TestDrag(["hello" as NSString]), link = TestDrag([URL(string: "https://example.com")! as NSURL])
        expect(target.view.draggingEntered(text), [], "text is turned down")
        expect(target.view.draggingEntered(link), [], "a web link is turned down")
        expect(target.closes, 0, "neither closes the panel")
    },
    {
        // The drop itself takes a real drag: AppKit hands over promised files at no other time.
        let target = TestTarget(), delegate = TestPromise()
        let drag = TestDrag([NSFilePromiseProvider(fileType: UTType.plainText.identifier, delegate: delegate)])
        expect(target.view.draggingEntered(drag), .copy, "a promised file shows the green +")
        await wait(1.3)
        expect(target.sent, [], "a promised file waits for the drop")
        expect(target.view.draggingUpdated(drag), .copy, "and is still answered with a copy")
        target.view.draggingExited(drag)
    },
]

final class TestPromise: NSObject, NSFilePromiseProviderDelegate {
    func filePromiseProvider(_ provider: NSFilePromiseProvider, fileNameForType type: String) -> String { "promised.txt" }
    nonisolated func filePromiseProvider(
        _ provider: NSFilePromiseProvider, writePromiseTo url: URL, completionHandler: @escaping ((any Error)?) -> Void
    ) {}
}

func testMissingFiles() {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let there = folder.appending(path: "år 100%.txt"), gone = folder.appending(path: "gone.txt"), link = folder.appending(path: "link")
    try! Data().write(to: there)
    try! FileManager.default.createSymbolicLink(at: link, withDestinationURL: gone)

    expect(AirDrop.missingFilesMessage([there, folder]), nil, "a file and a folder that exist")
    expect(AirDrop.missingFilesMessage([there, gone]), "“gone.txt” could not be found. It may have been moved or deleted.", "one missing file")
    expect(AirDrop.missingFilesMessage([link, gone, there]), "“link” and 1 more could not be found. They may have been moved or deleted.", "a broken link counts as missing")

    // Finder drags a file by its number on the disk, not by its path.
    let numbered = CFURLCreateFileReferenceURL(nil, there as CFURL, nil)!.takeRetainedValue()
    expect(AirDrop.missingFilesMessage([numbered as URL]), nil, "a file from Finder")
    try! FileManager.default.removeItem(at: there)
    let deleted = numbered as URL
    expect(AirDrop.missingFilesMessage([deleted]), "The file could not be found. It may have been moved or deleted.", "a file from Finder, deleted during the drag")
    expect(AirDrop.missingFilesMessage([deleted, deleted]), "2 files could not be found. They may have been moved or deleted.", "two of them")
    expect(AirDrop.missingFilesMessage([deleted, gone]), "“gone.txt” and 1 more could not be found. They may have been moved or deleted.", "the one that has a name is named")
}
