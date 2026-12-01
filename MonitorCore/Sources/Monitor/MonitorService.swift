import AppKit
import Combine

let checkInterval: TimeInterval = 1.0

public enum DockReadStatus {
    case readable
    case permissionRequired
    case unavailable
}

public struct MonitorService {
    // Actual Dock reads, rather than global Accessibility trust, determine access.
    public static let dockReadStatus = CurrentValueSubject<DockReadStatus, Never>(.unavailable)
    public static let observerStatus = PassthroughSubject<Bool, Never>()
    private static var observedAppInfos: [String: ObservedAppInfo] = [:]
    private static var timer: Timer?
    private static var wakeObserver: NSObjectProtocol?
    private static var dockPID: pid_t?
    private static var dockObserver: AXObserver?

    public static func setupObservers() {
        guard timer == nil else { return }

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { _ in
            resetDockConnection()
            refreshBadges()
        }
        let pollTimer = Timer(timeInterval: checkInterval, repeats: true) { _ in
            refreshBadges()
        }
        timer = pollTimer
        RunLoop.main.add(pollTimer, forMode: .default)
        pollTimer.fire()
    }

    public static func observe(appName: String, onUpdate: @escaping (String?) -> Void) {
        observedAppInfos[appName] = ObservedAppInfo(appElement: nil, onBadgeUpdate: onUpdate)
    }

    public static func unObserve(appName: String) {
        print("Un observe \(appName)")
        observedAppInfos.removeValue(forKey: appName)
    }

    public static func isMonitoredAppRunning(bundleIdentifier: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).isEmpty
    }

    public static func getBadgeText(appName: String) -> String? {
        guard let element = observedAppInfos[appName]?.appElement else { return nil }
        return try? readAttribute("AXStatusLabel" as CFString, from: element) as? String
    }

    private static func resetDockConnection() {
        if let observer = dockObserver {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        }
        dockObserver = nil
        dockPID = nil
        invalidateAppElements()
    }

    private static func invalidateAppElements() {
        for name in observedAppInfos.keys {
            observedAppInfos[name]?.appElement = nil
        }
    }

    private static func refreshBadges() {
        let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").last?.processIdentifier
        if pid != dockPID {
            resetDockConnection()
            dockPID = pid
        }
        guard let pid = pid else {
            reportReadStatus(.unavailable)
            return
        }
        if dockObserver == nil {
            attachDockObserver(pid: pid)
        }

        var didReadDock = false
        for (name, info) in observedAppInfos {
            if let element = info.appElement {
                do {
                    let badge = try readAttribute("AXStatusLabel" as CFString, from: element)
                    didReadDock = true
                    info.onBadgeUpdate(badge as? String)
                    continue
                } catch DockReadError.permissionRequired {
                    invalidateAppElements()
                    reportReadStatus(.permissionRequired)
                    return
                } catch {
                    observedAppInfos[name]?.appElement = nil
                }
            }
            do {
                let element = try findAppElement(appName: name, pid: pid)
                let badge = try element.flatMap { try readAttribute("AXStatusLabel" as CFString, from: $0) }
                didReadDock = true
                observedAppInfos[name]?.appElement = element
                info.onBadgeUpdate(badge as? String)
            } catch DockReadError.permissionRequired {
                invalidateAppElements()
                reportReadStatus(.permissionRequired)
                return
            } catch {
                // The Dock snapshot is incomplete. Retry next tick without requesting broader access.
                continue
            }
        }
        reportReadStatus(didReadDock ? .readable : .unavailable)
    }

    private static func reportReadStatus(_ status: DockReadStatus) {
        dockReadStatus.send(status)
        observerStatus.send(status == .readable)
    }

    private static func attachDockObserver(pid: pid_t) {
        var candidate: AXObserver?
        guard AXObserverCreate(pid, { _, _, _, _ in
            MonitorService.invalidateAppElements()
        }, &candidate) == .success, let observer = candidate else { return }

        let dock = AXUIElementCreateApplication(pid)
        for notification in [kAXCreatedNotification, kAXUIElementDestroyedNotification] {
            guard AXObserverAddNotification(observer, dock, notification as CFString, nil) == .success else { return }
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        dockObserver = observer
    }

    private static func findAppElement(appName: String, pid: pid_t) throws -> AXUIElement? {
        let dock = AXUIElementCreateApplication(pid)
        let dockChildren = try getSubElements(root: dock)
        guard !dockChildren.isEmpty else { throw DockReadError.unavailable }

        // Get badge text by lookup dock elements
        for child in dockChildren {
            let title = try readAttribute(kAXTitleAttribute as CFString, from: child)
            if let titleStr = title as? String,
               titleStr == appName {
                return child
            }
        }

        return nil
    }

    private static func getSubElements(root: AXUIElement) throws -> [AXUIElement] {
        guard let value = try readAttribute(kAXChildrenAttribute as CFString, from: root) else { return [] }
        guard let children = value as? [AXUIElement] else { throw DockReadError.unavailable }
        var result = children
        for child in children {
            result.append(contentsOf: try getSubElements(root: child))
        }
        return result
    }

    private static func readAttribute(_ attribute: CFString, from element: AXUIElement) throws -> CFTypeRef? {
        var value: CFTypeRef?
        switch AXUIElementCopyAttributeValue(element, attribute, &value) {
        case .success:
            return value
        case .noValue, .attributeUnsupported:
            return nil
        case .apiDisabled:
            throw DockReadError.permissionRequired
        default:
            throw DockReadError.unavailable
        }
    }
}

private enum DockReadError: Error {
    case permissionRequired
    case unavailable
}

private struct ObservedAppInfo {
    var appElement: AXUIElement?
    let onBadgeUpdate: (String?) -> Void
}
