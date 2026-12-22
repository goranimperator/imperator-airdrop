import AppKit

/// What the app does with AirDrop: opens Finder's AirDrop window, and hands files to
/// the system's AirDrop sheet.
enum AirDrop {
    static func openWindow() {
        let app = URL(filePath: "/System/Library/CoreServices/Finder.app/Contents/Applications/AirDrop.app", directoryHint: .checkFileSystem)
        if !NSWorkspace.shared.open(app) {
            showAlert(title: "AirDrop Did Not Open", message: "In Finder, choose Go > AirDrop instead.")
        }
    }

    /// False when nothing was sent. A drop answers with it, and macOS then slides the
    /// file back to where it came from.
    static func send(_ files: [URL]) -> Bool {
        if let message = missingFilesMessage(files) {
            showAlert(title: "Cannot Send via AirDrop", message: message)
            return false
        }

        guard let service = NSSharingService(named: .sendViaAirDrop) else {
            showAlert(title: "AirDrop Unavailable", message: "Make sure Bluetooth and Wi-Fi are enabled.")
            return false
        }

        guard service.canPerform(withItems: files) else {
            showAlert(title: "Cannot Send via AirDrop", message: "Make sure AirDrop is enabled in System Settings.")
            return false
        }

        service.perform(withItems: files)
        return true
    }

    /// What to say when a file is gone, or nil when every file is there. AirDrop itself turns
    /// a missing file down without a reason, and accepts a list where only some are missing.
    static func missingFilesMessage(_ files: [URL]) -> String? {
        let missing = files.filter { !FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) }
        // Finder drags a file by its number on the disk, which gives no name once the
        // file is gone.
        let name = missing.map(\.lastPathComponent).first { !$0.isEmpty }
        return switch (missing.count, name) {
        case (0, _): nil
        case (1, nil): "The file could not be found. It may have been moved or deleted."
        case (1, let name?): "“\(name)” could not be found. It may have been moved or deleted."
        case (let count, nil): "\(count) files could not be found. They may have been moved or deleted."
        case (let count, let name?): "“\(name)” and \(count - 1) more could not be found. They may have been moved or deleted."
        }
    }

    /// Shown on the next turn of the run loop. Shown at once, it would run inside the
    /// drop and hold up the app the file was dragged from until someone clicks OK.
    static func showAlert(title: String, message: String) {
        RunLoop.main.perform {
            MainActor.assumeIsolated {
                NSApp.activate(ignoringOtherApps: true)
                let alert = NSAlert()
                alert.messageText = title
                alert.informativeText = message
                alert.alertStyle = .warning
                alert.runModal()
            }
        }
    }
}
