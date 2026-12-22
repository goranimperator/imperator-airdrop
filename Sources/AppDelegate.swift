import Cocoa
import Observation
import SwiftUI
import ServiceManagement

enum AppColors {
    static let brand = Color(red: 0xa0/255.0, green: 0x18/255.0, blue: 0x18/255.0)
}

class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var panel: MenuBarPanel!
    private var aboutPanel: NSPanel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        NSApp.appearance = NSAppearance(named: .darkAqua)
        UserDefaults.standard.set(0, forKey: "AppleAccentColor")
        ProcessInfo.processInfo.processName = "Imperator AirDrop"

        setupPopover()
        setupStatusItem()
        UpdateChecker.shared.start()

        if CommandLine.arguments.contains("--readme-screenshot") {
            openPanelForScreenshot()
        }
    }

    /// `make readme-screenshot`: opens the panel without a click and prints its
    /// window number, so the Makefile can capture exactly that window with
    /// `screencapture -l` (the real window, material and corners included, not a
    /// render). Nothing else changes; the Makefile quits the process afterwards.
    private func openPanelForScreenshot() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, let button = self.statusItem.button else { return }
            LaunchAtLogin.shared.refresh()
            self.panel.show(from: button)
            NSApp.activate(ignoringOtherApps: true)
            self.panel.makeKey()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                print("panel-window \(self.panel.windowNumber)")
                fflush(stdout)
            }
        }
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

        guard let button = statusItem.button else { return }
        let image = Bundle.main.image(forResource: "AirDropIcon")
        image?.isTemplate = true
        image?.size = NSSize(width: 14, height: 14)
        button.image = image
        button.toolTip = "Drop a file here to send via AirDrop"
        // The overlay below takes every mouse click. VoiceOver and other assistive
        // tools press the button itself, so it needs a name and an action of its own.
        button.setAccessibilityLabel("Imperator AirDrop")
        button.target = self
        button.action = #selector(togglePopover)

        let dropTarget = DropTargetView(frame: button.bounds)
        dropTarget.autoresizingMask = [.width, .height]
        dropTarget.button = button
        dropTarget.onTogglePopover = { [weak self] in self?.togglePopover() }
        dropTarget.onClosePopover = { [weak self] in self?.closePopover() }
        button.addSubview(dropTarget)
    }

    private func setupPopover() {
        let contentView = PopoverContentView(
            openAirDropAction: { [weak self] in self?.openAirDrop() },
            aboutAction: { [weak self] in self?.showAbout() },
            quitAction: { NSApp.terminate(nil) },
            layoutChanged: { [weak self] in self?.refitPanel() }
        )
        // A MenuBarPanel rather than an NSPopover. macOS 27 draws its own menu
        // bar panels as plain rounded rectangles: a 16.75 pt continuous corner, no arrow
        // and no animation, measured off Control Centre's Wi-Fi panel. An
        // NSPopover draws none of that and exposes none of it for adjustment.
        // No fixed contentHeight: the update row comes and goes, so the
        // panel opens at the content's fitting size.
        panel = MenuBarPanel(content: contentView, width: 340)
    }

    /// Resizes an open panel when its content changes height, which happens
    /// when Check Now finds a release while the panel is up. The top edge stays
    /// under the menu bar and the panel grows downward. `show(from:)` is not
    /// called again for this: it would install a second set of monitors.
    private func refitPanel() {
        // One run loop later, so SwiftUI has laid out the new rows first.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.panel.isShown, let content = self.panel.contentView else { return }
            content.layoutSubtreeIfNeeded()
            let height = content.fittingSize.height
            guard height > 0, abs(height - content.frame.height) > 0.5 else { return }
            let top = self.panel.frame.maxY
            self.panel.setContentSize(NSSize(width: self.panel.frame.width, height: height))
            self.panel.setFrameTopLeftPoint(NSPoint(x: self.panel.frame.minX, y: top))
        }
    }

    @objc private func togglePopover() {
        if panel.isShown {
            closePopover()
        } else {
            guard let button = statusItem.button else { return }
            LaunchAtLogin.shared.refresh()
            panel.show(from: button)
            // Active and key, or AppKit draws the switches in their inactive grey and
            // Escape goes to the app in front (brandbook 6.1).
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKey()
        }
    }

    private func closePopover() {
        panel.close()
    }

    @objc private func showAbout() {
        if let existing = aboutPanel, existing.isVisible {
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            return
        }
        let created = AboutPanel.make()
        created.center()
        // Ordering front is not enough from an LSUIElement app: without the
        // activation the panel is created behind whatever the user was in.
        NSApp.activate(ignoringOtherApps: true)
        created.makeKeyAndOrderFront(nil)
        aboutPanel = created
    }


    @objc private func openAirDrop() {
        NSWorkspace.shared.open(URL(filePath: "/System/Library/CoreServices/Finder.app/Contents/Applications/AirDrop.app", directoryHint: .checkFileSystem))
    }
}

struct PopoverContentView: View {
    let openAirDropAction: () -> Void
    let aboutAction: () -> Void
    let quitAction: () -> Void
    let layoutChanged: () -> Void

    @AppStorage(UpdateChecker.enabledKey) private var checkForUpdates = true
    @State private var updatesExpanded = false
    /// State, not storage: opens the accordion once per launch when an update
    /// first appears, so a user who collapses it again is not fought on every
    /// status change.
    @State private var autoExpanded = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if let icon = Bundle.main.image(forResource: "AirDropIcon") {
                    Image(nsImage: icon)
                        .renderingMode(.template)
                        .resizable()
                        .frame(width: 16, height: 16)
                        .foregroundStyle(.white)
                }
                Text("Imperator AirDrop")
                    .font(.headline)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider()

            // Brandbook 9.1: the header holds the glyph and the name, nothing else.
            // The app's one action is a red button in the body (7.1, D-63).
            Button(action: openAirDropAction) {
                Text("Open AirDrop")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background { RoundedRectangle(cornerRadius: 6, style: .continuous).fill(AppColors.brand) }
                    .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(PressedButtonStyle())
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider()

            // Brandbook 7.4, "The UPDATES accordion": a menu bar app with no
            // settings window keeps the update rows behind an accordion, the
            // last band of the body, directly above the footer divider. It is
            // collapsed, and opens itself the first time an update shows up,
            // because this panel row is the only place an available update is
            // seen once notification permission is denied.
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    // No animation: the panel resizes in one step, so the rows
                    // must appear in the same step, not fade in after it.
                    updatesExpanded.toggle()
                    layoutChanged()
                } label: {
                    HStack {
                        // Stays .secondary whatever the status. Brandbook 7.4: #A01818
                        // measures 1.04:1 on this material against the 4.5:1 WCAG AA
                        // asks of small text, so red reads worse than the grey it
                        // replaces. The accordion opening itself carries the news.
                        Text("Updates".uppercased())
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.secondary)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .rotationEffect(.degrees(updatesExpanded ? 90 : 0))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, updatesExpanded ? 0 : 12)

                if updatesExpanded {
                    updateRows
                        .padding(.horizontal, 16)
                        .padding(.top, 12)
                        .padding(.bottom, 12)
                }
            }

            Divider()

            // FOOTER: Open at Login on the left, actions on the right.
            HStack {
                LaunchAtLoginToggle()
                Spacer()
                Button(action: aboutAction) {
                    Text("About")
                        .font(.caption)
                }
                .buttonStyle(PressedButtonStyle())
                Button(action: quitAction) {
                    Text("Quit")
                        .font(.caption)
                }
                .buttonStyle(PressedButtonStyle())
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .frame(width: 340)
        // Brandbook 6.1: the tint over the panel's material, which is what
        // every Imperator menu bar app paints. This was left bare while the app
        // used an NSPopover, because that control paints its own chrome and a
        // second fill on top read as a panel inside a panel. MenuBarPanel puts
        // the system's `.popover` material down and nothing else, so the tint
        // belongs here again.
        .background(Color.black.opacity(0.15))
        .onChange(of: UpdateChecker.shared.status) { _, status in
            if case .available = status, !autoExpanded {
                autoExpanded = true
                updatesExpanded = true
            }
            layoutChanged()
        }
    }

    /// The two rows from UPDATE-CHECKER.md: the label with the switch on the
    /// right, then the status line with Download and Check Now on the right.
    private var updateRows: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Text("Check for updates")
                    .font(.caption)
                Spacer()
                Toggle("Check for updates", isOn: $checkForUpdates)
                    .toggleStyle(.switch)
                    .tint(AppColors.brand)
                    // scaleEffect shrinks the drawing but not the layout frame,
                    // so a centre-anchored switch floats about 12pt in from the
                    // edge. Anchoring the scale at the trailing edge pins it.
                    .scaleEffect(0.55, anchor: .trailing)
                    .labelsHidden()
                    .onChange(of: checkForUpdates) { _, on in
                        if on { UpdateChecker.shared.checkIfDue() }
                    }
            }
            // Brandbook 7.2: the scaled switch draws about 13pt tall but keeps its
            // 24pt layout height. Holding the row to the text's height keeps the
            // gap above and below the same as every other row.
            .frame(height: 16)
            HStack(spacing: 8) {
                Text(updateStatus)
                    .font(.caption)
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
                Spacer()
                if let update = UpdateChecker.shared.available {
                    Button(action: { UpdateChecker.open(update.page) }) {
                        Text("Download").font(.caption)
                    }
                    .buttonStyle(PressedButtonStyle())
                }
                Button(action: { Task { await UpdateChecker.shared.check() } }) {
                    Text("Check Now").font(.caption)
                }
                .buttonStyle(PressedButtonStyle())
                .disabled(UpdateChecker.shared.status == .checking)
            }
        }
    }

    /// Kept short: it shares a 340pt row with the switch and Check Now. The
    /// version itself is in About.
    private var updateStatus: String {
        switch UpdateChecker.shared.status {
        case .idle: return "Version \(UpdateChecker.currentVersion)"
        case .checking: return "Checking\u{2026}"
        case .upToDate: return "Up to date, version \(UpdateChecker.currentVersion)"
        case .failed: return "Could not reach GitHub"
        case .available(let release): return "Version \(release.version) is available"
        }
    }
}

/// Brandbook 7.2: the login item behind the Open at Login switch, one shared value.
@MainActor
@Observable
final class LaunchAtLogin {
    static let shared = LaunchAtLogin()

    private(set) var isEnabled = SMAppService.mainApp.status == .enabled
    @ObservationIgnored private var observer: NSObjectProtocol?
    /// Each read takes a ticket, and only the newest may write: a read started before a
    /// click could otherwise land after it and turn the switch back.
    @ObservationIgnored private var generation = 0

    /// One observer for the whole app: each switch used to refresh on every activation.
    private init() {
        observer = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    /// Asks the login items service off the main thread; the answer lands on main.
    func refresh() {
        generation += 1
        let ticket = generation
        Task {
            let enabled = await Self.readStatus()
            guard ticket == generation, isEnabled != enabled else { return }
            isEnabled = enabled
        }
    }

    @concurrent
    nonisolated private static func readStatus() async -> Bool {
        return SMAppService.mainApp.status == .enabled
    }

    /// The click, and the only path that writes.
    func set(_ enabled: Bool) {
        isEnabled = enabled   // the switch follows the click at once
        let service = SMAppService.mainApp
        do {
            if enabled { try service.register() } else { try service.unregister() }
        } catch {}
        // A login item switched off in System Settings needs the user's approval there.
        if enabled, service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        refresh()   // what macOS did, not what was asked
    }
}

struct LaunchAtLoginToggle: View {
    private let login = LaunchAtLogin.shared

    var body: some View {
        let isOn = login.isEnabled
        // Brand book 7.2: 8pt from the label to the drawn switch, scaled from the
        // label's side.
        HStack(spacing: 8) {
            Text("Open at Login")
                .font(.caption)
            // A binding with an action, never onChange: the click is the only write.
            Toggle("Open at Login", isOn: Binding(get: { isOn }, set: { login.set($0) }))
                .toggleStyle(.switch)
                .scaleEffect(0.55, anchor: .leading)
                .tint(AppColors.brand)
                .labelsHidden()
        }
        // Brandbook 7.2: see the note on the update row. Without this the footer
        // band is 48pt tall instead of 40pt and its text floats in extra space.
        .frame(height: 16)
        // Login Items can change in System Settings: read macOS again whenever it shows.
        .onAppear { login.refresh() }
    }
}

/// Brandbook 7.1: a button has no hover state. Full opacity at all times; the
/// only feedback is 0.7 while the mouse button is held down.
struct PressedButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.primary)
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1.0) : 0.4)
    }
}

/// Brandbook 10: a standalone panel, not a sheet and not a second popover.
///
/// Ported from imperator-widget-clock, which worked out both traps this app used
/// to fall into: a panel that vanishes on the first outside click, and an icon
/// that silently resolves to nothing.
enum AboutPanel {
    /// Brandbook 10.2: 300 x 260. The panel grows if the content needs more, and
    /// never carries an explicit height on the view: a frame is a proposal that
    /// children are free to overflow, and the window would size itself to the
    /// overflow instead.
    static let width: CGFloat = 300
    static let specifiedHeight: CGFloat = 260

    static func make() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: width, height: specifiedHeight),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.titlebarAppearsTransparent = true
        panel.titleVisibility = .hidden
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        // An NSPanel hides itself when its app deactivates, and this app is an
        // LSUIElement that goes inactive the moment anything else is clicked.
        // Left at the default the panel disappears behind the first click
        // outside it.
        panel.hidesOnDeactivate = false
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.contentViewController = NSHostingController(rootView: AboutView())
        // Setting contentViewController resizes the window to the hosted view's
        // fitting size, and a SwiftUI view that has not laid out yet reports
        // zero. Without this the panel comes up 0x0 and the contentRect above is
        // thrown away.
        if let hosted = panel.contentViewController?.view {
            hosted.layoutSubtreeIfNeeded()
            panel.setContentSize(NSSize(width: width,
                                        height: max(specifiedHeight, hosted.fittingSize.height)))
        } else {
            panel.setContentSize(NSSize(width: width, height: specifiedHeight))
        }
        return panel
    }

}

/// Brandbook 10.3, in its order: icon, name, version, copyright, website.
struct AboutView: View {

    /// Both read from the bundle, so the panel cannot claim a version the build
    /// does not carry.
    static func versionText(from bundle: Bundle = .main) -> String {
        let short = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "Version \(short) (Build \(build))"
    }

    /// Brandbook 10.4: the end year is stamped at launch, because a plist cannot
    /// hold a value that moves.
    static func copyrightText(year: Int = Calendar.current.component(.year, from: Date())) -> String {
        "\u{00A9} 1986-\(year) Goran Imperator"
    }

    static let websiteURL = URL(string: "https://www.goranimperator.com")!

    /// Loaded by name rather than through `NSApp.applicationIconImage`, which
    /// returns an empty image in an LSUIElement app. An empty image in SwiftUI
    /// is not a 64pt blank: the view takes no space at all, so the panel lays
    /// out short with no icon and no gap where one should be.
    static var iconImage: NSImage {
        if let named = NSImage(named: "AppIcon") { return named }
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let fromFile = NSImage(contentsOf: url) {
            return fromFile
        }
        return NSApp.applicationIconImage ?? NSImage()
    }

    var body: some View {
        VStack(spacing: 12) {
            Image(nsImage: AboutView.iconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 64, height: 64)

            Text("Imperator AirDrop")
                .font(.headline)

            Text(AboutView.versionText())
                .font(.caption)
                .foregroundStyle(.secondary)

            Text(AboutView.copyrightText())
                .font(.caption)
                .foregroundStyle(.secondary)

            // A Button rather than a Text with a tap gesture: a tap gesture is
            // reachable by the mouse alone, and this is the one link in the app.
            Button {
                NSWorkspace.shared.open(AboutView.websiteURL)
            } label: {
                // Brandbook 10.3: the version line's colour, never red, never underlined.
                Text("www.goranimperator.com")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(PressedButtonStyle())
            .help("Open www.goranimperator.com")
        }
        .padding(24)
        .frame(width: AboutPanel.width)
        .fixedSize(horizontal: false, vertical: true)
    }
}
