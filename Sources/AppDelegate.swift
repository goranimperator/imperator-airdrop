import Cocoa
import SwiftUI
import ServiceManagement

enum AppColors {
    static let brand = Color(red: 0xa0/255.0, green: 0x18/255.0, blue: 0x18/255.0)
    static let brandFaded = brand.opacity(0.25)
    static let accent = Color(red: 0.43, green: 0.05, blue: 0.05)
    static let brandNS = NSColor(red: 0xa0/255.0, green: 0x18/255.0, blue: 0x18/255.0, alpha: 1.0)
}

extension View {
    func expandTapTarget() -> some View {
        contentShape(Rectangle())
    }
}

class AppDelegate: NSObject, NSApplicationDelegate, ObservableObject {
    private var statusItem: NSStatusItem!
    private var panel: MenuBarPanel!
    private var aboutPanel: NSPanel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        NSApp.appearance = NSAppearance(named: .darkAqua)
        UserDefaults.standard.set(0, forKey: "AppleAccentColor")
        ProcessInfo.processInfo.setValue("Imperator AirDrop", forKey: "processName")

        setupPopover()
        setupStatusItem()
        setupEventMonitor()
        UpdateChecker.shared.start()
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

        guard let button = statusItem.button else { return }
        let image = Bundle.main.image(forResource: "AirDropIcon")
        image?.isTemplate = true
        image?.size = NSSize(width: 14, height: 14)
        button.image = image
        button.toolTip = "Drop a file here to send via AirDrop"

        let dropTarget = DropTargetView(frame: button.bounds)
        dropTarget.autoresizingMask = [.width, .height]
        dropTarget.button = button
        dropTarget.statusItem = statusItem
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
        // bar panels as plain rounded rectangles: a 17.50 pt corner, no arrow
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

    private func setupEventMonitor() {
        // The click-outside dismissal lives in MenuBarPanel, which owns the
        // same monitor plus the exception for the status item's own click.
    }

    @objc private func togglePopover() {
        if panel.isShown {
            closePopover()
        } else {
            guard let button = statusItem.button else { return }
            panel.show(from: button)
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
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app/Contents/Applications/AirDrop.app"))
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
                        .frame(width: 14, height: 14)
                        .foregroundStyle(.white)
                }
                Text("Imperator AirDrop")
                    .font(.headline)
                Spacer()
                HoverButton(action: openAirDropAction) {
                    Text("Open AirDrop")
                        .font(.caption)
                }
            }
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
                .padding(.top, 12.5)
                .padding(.bottom, updatesExpanded ? 0 : 13)

                if updatesExpanded {
                    updateRows
                        .padding(.horizontal, 16)
                        .padding(.top, 12)
                        .padding(.bottom, 13)
                }
            }

            Divider()

            // FOOTER: Open at Login on the left, actions on the right.
            HStack {
                LaunchAtLoginToggle()
                Spacer()
                HoverButton(action: aboutAction) {
                    Text("About")
                        .font(.caption)
                }
                HoverButton(action: quitAction) {
                    Text("Quit")
                        .font(.caption)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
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
                Toggle("", isOn: $checkForUpdates)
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
            HStack(spacing: 8) {
                Text(updateStatus)
                    .font(.caption)
                    .foregroundStyle(UpdateChecker.shared.available == nil
                                     ? Color.secondary : AppColors.brand)
                    .lineLimit(1)
                Spacer()
                if let update = UpdateChecker.shared.available {
                    HoverButton(action: { UpdateChecker.open(update.page) }) {
                        Text("Download").font(.caption)
                    }
                }
                HoverButton(action: { Task { await UpdateChecker.shared.check() } }) {
                    Text("Check Now").font(.caption)
                }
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

struct LaunchAtLoginToggle: View {
    @State private var isEnabled = SMAppService.mainApp.status == .enabled
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 6) {
            Text("Open at Login")
                .font(.caption)
            Toggle("", isOn: $isEnabled)
                .toggleStyle(.switch)
                .scaleEffect(0.55)
                .tint(AppColors.brand)
                .labelsHidden()
                .onChange(of: isEnabled) { _, newValue in
                    do {
                        if newValue { try SMAppService.mainApp.register() }
                        else { try SMAppService.mainApp.unregister() }
                    } catch {
                        isEnabled = SMAppService.mainApp.status == .enabled
                    }
                }
        }
        .opacity(isHovered ? 1.0 : 0.45)
        .animation(.easeInOut(duration: 0.2), value: isHovered)
        .onHover { isHovered = $0 }
    }
}

struct HoverButton<Label: View>: View {
    let action: () -> Void
    @ViewBuilder let label: () -> Label
    @State private var isHovered = false

    var body: some View {
        Button(action: action) { label() }
            .buttonStyle(.plain)
            .foregroundStyle(.primary)
            .opacity(isHovered ? 1.0 : 0.45)
            .animation(.easeInOut(duration: 0.2), value: isHovered)
            .onHover { isHovered = $0 }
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
    @State private var isLinkHovered = false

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
                .foregroundStyle(.tertiary)

            // A Button rather than a Text with a tap gesture: a tap gesture is
            // reachable by the mouse alone, and this is the one link in the app.
            Button {
                NSWorkspace.shared.open(AboutView.websiteURL)
            } label: {
                Text("goranimperator.com")
                    .font(.caption)
                    .foregroundStyle(AppColors.brand)
                    .underline(isLinkHovered)
            }
            .buttonStyle(.plain)
            .onHover { isLinkHovered = $0 }
            .help("Open goranimperator.com")
        }
        .padding(24)
        .frame(width: AboutPanel.width)
        .fixedSize(horizontal: false, vertical: true)
    }
}
