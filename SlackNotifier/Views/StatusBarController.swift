import AppKit
import Combine
import Monitor

let defaultIconSize: CGFloat = 20
let defaultIcon = NSImage(named: "SlackMenuBarIcon")!

// Keep the colored badge outside the template image rendered by NSStatusBarButton.
private final class BadgeOverlayView: NSView {
    var image: NSImage? {
        didSet { needsDisplay = true }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let button = superview as? NSStatusBarButton,
              let image = image,
              let imageRect = button.cell?.imageRect(forBounds: button.bounds) else { return }
        image.draw(in: convert(imageRect, from: button), from: .zero,
                   operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
}

class StatusBarController: NSObject {
    private var statusBar: NSStatusBar!
    private var isDark = false
    private var latestBadgeText = ""
    private let badgeOverlay = BadgeOverlayView()
    private var dockReadSubscription: AnyCancellable?
    public var statusItem: NSStatusItem!
    public var monitoredApp: MonitoredApp? {
        didSet {
            refreshIcon()
        }
    }
    private var monitoredAppIcon: NSImage?

    override init() {
        super.init()
        setupStatusBar()
        dockReadSubscription = MonitorService.dockReadStatus
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] status in
                guard let self = self else { return }
                if status != .readable {
                    // A missing permission is not an unread count of zero. Keep setup reachable.
                    self.updateBadgeText(nil, force: true)
                }
                switch status {
                case .readable:
                    self.statusItem.button?.toolTip = "Slack Notifier — click to open Slack; right-click for options"
                case .permissionRequired:
                    self.statusItem.button?.toolTip = "Slack Notifier — Dock badge access needed; right-click to set up"
                case .unavailable:
                    self.statusItem.button?.toolTip = "Slack Notifier — Dock badge unavailable; right-click for access help"
                }
            }
    }

    func setupStatusBar(icon: NSImage? = nil) {
        statusBar = .system
        statusItem = statusBar.statusItem(withLength: defaultIconSize)
        if let statusBarButton = statusItem.button {
            statusBarButton.sendAction(on: [.leftMouseUp, .rightMouseUp])
            statusBarButton.image = icon ?? defaultIcon
            statusBarButton.image?.size = NSSize(width: defaultIconSize, height: defaultIconSize)
            statusBarButton.image?.isTemplate = true
            statusBarButton.imagePosition = .imageLeft
            statusBarButton.action = #selector(onIconClicked(sender:))
            statusBarButton.target = self
            badgeOverlay.frame = statusBarButton.bounds
            badgeOverlay.autoresizingMask = [.width, .height]
            badgeOverlay.setAccessibilityElement(false)
            statusBarButton.addSubview(badgeOverlay)
            statusBarButton.toolTip = "Slack Notifier — click to open Slack; right-click for options"
        }
    }

    func refreshIcon() {
        monitoredAppIcon = defaultIcon.copy() as? NSImage

        if(AppSettings.isIconMask(for: monitoredApp?.appName ?? "") && isDark) {
            monitoredAppIcon = monitoredAppIcon?.invert()
        }

        updateBadgeText(latestBadgeText, force: true)
    }

    @objc func onIconClicked(sender: AnyObject) {
        let isRightClick = NSApp.currentEvent?.isRightClick == true
        let isOptionKeyHolding = NSEvent.modifierFlags.contains(.option)
        if isRightClick || isOptionKeyHolding {
            let menu = NSMenu()
            let permissionTitle = MonitorService.dockReadStatus.value == .permissionRequired
                ? "Set Up Dock Badge Access…" : "Dock Badge Access…"
            let permissionItem = menu.addItem(withTitle: permissionTitle, action: #selector(showDockAccessHelp), keyEquivalent: "")
            permissionItem.target = self
            menu.addItem(.separator())
            let quitItem = menu.addItem(withTitle: "Quit Slack Notifier", action: #selector(quit), keyEquivalent: "q")
            quitItem.target = self
            if let button = statusItem.button {
                statusItem.menu = menu
                button.performClick(nil)
                statusItem.menu = nil
            }
        } else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: MonitorEngine.slackBundleId) {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func showDockAccessHelp() {
        let alert = NSAlert()
        alert.messageText = "Read Slack’s Dock badge"
        let settingsURL: URL
        if #available(macOS 27.3, *) {
            alert.informativeText = "Slack Notifier reads the count from Dock, not Slack’s windows. Opening Slack needs no permission.\n\nIn Privacy & Security → System & App Protection Override, add Slack Notifier and choose specific apps. Select Dock (/System/Library/CoreServices/Dock.app) if macOS offers it, with access At Any Time for background badge checks.\n\nDo not choose Bypass System Protections. If Dock cannot be selected or access still fails, leave the broad override off; this macOS version may not support the restriction we need.\n\nPreviously granted broad access must be removed in System Settings before adding restricted access. Badge checks resume automatically when access is available."
            // Open the documented parent pane instead of relying on an undocumented new pane ID.
            settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security")!
        } else {
            alert.informativeText = "Slack Notifier uses Accessibility only to read Slack’s badge from Dock. Opening Slack needs no permission.\n\nIn Privacy & Security → Accessibility (called Device Control and Data Access on some versions), enable Slack Notifier. Older macOS versions grant broad Accessibility access and cannot restrict it to Dock. If you prefer not to grant it, you can still click the icon to open Slack, but the unread count will be unavailable.\n\nFull Disk Access, Screen Recording, Input Monitoring, and Automation permissions are not needed. Badge checks resume automatically when access is available."
            settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        }
        alert.addButton(withTitle: "Open Privacy Settings")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(settingsURL)
        }
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    func monitorApp(app: MonitoredApp) {
        monitoredApp = app

        let appName = app.appName
        statusItem.autosaveName = "SlackNotifier_\(app.bundleId)"
        updateBadgeText(nil)

        guard let monitoredAppIcon = monitoredAppIcon else {
            return
        }
        updateBadgeIcon(icon: monitoredAppIcon, size: CGSize(width: defaultIconSize, height: defaultIconSize))

        MonitorService.observe(appName: appName) { [weak self] badge in
            let appRunning = MonitorService.isMonitoredAppRunning(bundleIdentifier: app.bundleId)
            let appIsNotRunningAndIconShouldBeHidden = AppSettings.hideWhenAppNotRunning && !appRunning
            let badgeIsEmptyAndIconShouldBeHidden = AppSettings.hideWhenNothingComing && (badge.isNil || badge?.isEmpty == true)

            if appIsNotRunningAndIconShouldBeHidden || badgeIsEmptyAndIconShouldBeHidden {
                self?.hideStatusBar()
            } else {
                let currentIsDark = self?.statusItem.button?.effectiveAppearance.name.rawValue.lowercased().contains("dark") ?? false
                if(self?.isDark != currentIsDark) {
                    self?.isDark = currentIsDark
                    self?.refreshIcon()
                }

                self?.updateBadgeText(badge)
            }
        }
    }

    func hideStatusBar() {
        statusItem.isVisible = false
    }

    func updateBadgeText(_ text: String?, force: Bool = false) {
        statusItem.isVisible = true

        guard !AppSettings.showOnlyAppIcon else {
            latestBadgeText = text ?? ""
            refreshAppIcon()
            return
        }

        let newText = text ?? ""
        guard force || latestBadgeText != newText else {
            return
        }

        let textWidth = (text ?? "")
            .width(withConstrainedHeight: defaultIconSize, font: .systemFont(ofSize: 14))
        statusItem.length = defaultIconSize + textWidth

        guard let monitoredAppIcon = monitoredAppIcon else {
            return
        }

        if AppSettings.showAsRedBadge {
            badgeOverlay.image = newText.isEmpty ? nil : monitoredAppIcon.addBadgeToImage(drawText: newText, includingIcon: false)
            let defaultIcon = monitoredAppIcon
            let adjustedIcon = (newText.isEmpty && AppSettings.grayoutIconWhenNothingComing) ? (defaultIcon.grayOut() ?? defaultIcon) : defaultIcon
            updateBadgeIcon(icon: adjustedIcon)
            statusItem.length = defaultIconSize
            statusItem.button?.title = ""
        } else {
            badgeOverlay.image = nil
            let defaultIcon = monitoredAppIcon
            let adjustedIcon = (newText.isEmpty && AppSettings.grayoutIconWhenNothingComing) ? (defaultIcon.grayOut() ?? defaultIcon) : defaultIcon
            updateBadgeIcon(icon: adjustedIcon)
            statusItem.length = defaultIconSize + textWidth
            updateBadgeIcon(icon: adjustedIcon, size: CGSize(width: defaultIconSize, height: defaultIconSize))
            statusItem.button?.title = newText
        }

        latestBadgeText = newText
    }

    func refreshDisplayMode() {
        if AppSettings.showOnlyAppIcon {
            refreshAppIcon()
        } else {
            updateBadgeText(latestBadgeText, force: true)
        }
    }

    func refreshAppIcon() {
        badgeOverlay.image = nil
        guard let monitoredAppIcon else { return }
        let adjustedIcon = (latestBadgeText.isEmpty && AppSettings.grayoutIconWhenNothingComing) ? (monitoredAppIcon.grayOut() ?? monitoredAppIcon) : monitoredAppIcon
        statusItem.length = defaultIconSize
        statusItem.button?.title = ""
        updateBadgeIcon(icon: adjustedIcon, size: CGSize(width: defaultIconSize, height: defaultIconSize))
    }

    func updateBadgeIcon(icon: NSImage?, size: CGSize? = nil) {
        icon?.isTemplate = true
        statusItem.button?.image = icon
        if let iconSize = size ?? icon?.size {
            statusItem.button?.image?.size = iconSize
        }
    }

}

extension String {
    func width(withConstrainedHeight height: CGFloat, font: NSFont) -> CGFloat {
        let constraintRect = CGSize(width: .greatestFiniteMagnitude, height: height)
        let boundingBox = self.boundingRect(with: constraintRect, options: .usesLineFragmentOrigin, attributes: [NSAttributedString.Key.font: font], context: nil)

        return ceil(boundingBox.width)
    }
}

extension NSScreen {
    var safeAreaTopInset: CGFloat {
        guard #available(macOS 12, *) else { return 0 }
        return safeAreaInsets.top
    }

    static var screenWithMouse: NSScreen? {
        let mouseLocation = NSEvent.mouseLocation
        let screens = NSScreen.screens
        let screenWithMouse = (screens.first {
            NSMouseInRect(mouseLocation, $0.frame, false)
        })

        return screenWithMouse
    }
    var hasTopNotchDesign: Bool {
        guard #available(macOS 12, *) else { return false }
        return safeAreaInsets.top != 0
    }
}
