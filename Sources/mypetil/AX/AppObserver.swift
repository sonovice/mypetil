import AppKit
import ApplicationServices

/// Accessibility events the window manager reacts to.
enum WindowEvent {
    case windowCreated(pid: pid_t)
    case focusChanged(pid: pid_t)
    case appHidden(pid: pid_t)
    case appShown(pid: pid_t)
    case destroyed(CGWindowID)
    case moved(CGWindowID)
    case resized(CGWindowID)
    case minimized(CGWindowID)
    case deminimized(CGWindowID)
    case titleChanged(CGWindowID)
}

/// What mypetil needs to know about a window it meets for the first time. Taken off the main
/// thread, because a sleeping app can take seconds to answer.
struct WindowSnapshot {
    let id: CGWindowID
    let element: AXUIElement
    let title: String
    let isMinimized: Bool
    let isFullScreen: Bool
    let isResizable: Bool

    /// Nil for anything but ordinary windows (dialogs, palettes, popovers).
    init?(_ element: AXUIElement, id: CGWindowID) {
        guard element.string(kAXRoleAttribute) == kAXWindowRole,
              element.string(kAXSubroleAttribute) == kAXStandardWindowSubrole else { return nil }
        self.id = id
        self.element = element
        title = element.string(kAXTitleAttribute) ?? ""
        isMinimized = element.bool(kAXMinimizedAttribute) ?? false
        isFullScreen = element.bool(AXAttr.fullScreen) ?? false
        isResizable = element.isSettable(kAXSizeAttribute)
    }
}

/// Subscribes to the Accessibility notifications of one application.
///
/// App-level notifications are decoded via the element's pid. Window-level notifications
/// carry the CGWindowID in the refcon, because a destroyed element can no longer be asked
/// for its id.
///
/// Sendable because `watched` is only touched on the main thread and the rest never changes.
final class AppObserver: @unchecked Sendable {
    let pid: pid_t
    let app: AXUIElement
    /// For calls that may take long; one at a time and in order.
    let queue: DispatchQueue
    private let observer: AXObserver
    private var watched: [CGWindowID: AXUIElement] = [:]

    /// Receives every event; set once by the window manager.
    nonisolated(unsafe) static var sink: ((WindowEvent) -> Void)?

    private static let appNotifications = [
        kAXWindowCreatedNotification, kAXFocusedWindowChangedNotification,
        kAXApplicationHiddenNotification, kAXApplicationShownNotification,
    ]
    private static let windowNotifications = [
        kAXUIElementDestroyedNotification, kAXWindowMovedNotification, kAXWindowResizedNotification,
        kAXWindowMiniaturizedNotification, kAXWindowDeminiaturizedNotification, kAXTitleChangedNotification,
    ]

    /// Fails while the app is not ready for Accessibility yet. Waits for the app: call it off
    /// the main thread.
    init?(pid: pid_t) {
        var observer: AXObserver?
        guard AXObserverCreate(pid, appObserverCallback, &observer) == .success, let observer else { return nil }
        self.pid = pid
        self.app = .application(pid)
        self.observer = observer
        self.queue = DispatchQueue(label: "\(Log.subsystem).app.\(pid)", qos: .userInitiated)
        // Nobody waits for this one: a sleeping app gets the time it needs to wake up.
        AXUIElementSetMessagingTimeout(app, 6)
        defer { AXUIElementSetMessagingTimeout(app, 0) }   // back to the global timeout
        let results = Self.appNotifications.map { AXObserverAddNotification(observer, app, $0 as CFString, nil) }
        // Apps that are still launching refuse subscriptions, sleeping ones miss some of them;
        // the caller retries later.
        guard results.contains(.success), !results.contains(.cannotComplete) else { return nil }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
    }

    deinit {
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
    }

    /// The ids of the app's windows on the current desktop, with a snapshot of those not in
    /// `known`; nil if the app does not answer. Waits for the app.
    func listWindows(known: Set<CGWindowID>) -> (ids: Set<CGWindowID>, new: [WindowSnapshot])? {
        let elements = app.elements(kAXWindowsAttribute)
        var ids: Set<CGWindowID> = []
        var new: [WindowSnapshot] = []
        for element in elements {
            guard let id = element.windowID, ids.insert(id).inserted, !known.contains(id),
                  let snapshot = WindowSnapshot(element, id: id) else { continue }
            new.append(snapshot)
        }
        return UnresponsiveApps.contains(pid) ? nil : (ids, new)
    }

    func watch(_ window: AXUIElement, id: CGWindowID) {
        guard watched[id] == nil else { return }
        watched[id] = window
        let refcon = UnsafeMutableRawPointer(bitPattern: UInt(id))
        queue.async { [observer] in
            for n in Self.windowNotifications {
                AXObserverAddNotification(observer, window, n as CFString, refcon)
            }
        }
    }

    func unwatch(_ id: CGWindowID) {
        guard let window = watched.removeValue(forKey: id) else { return }
        queue.async { [observer] in
            for n in Self.windowNotifications {
                AXObserverRemoveNotification(observer, window, n as CFString)
            }
        }
    }

    fileprivate static func decode(_ element: AXUIElement, _ name: String, _ refcon: UnsafeMutableRawPointer?) -> WindowEvent? {
        let windowID = refcon.map { CGWindowID(truncatingIfNeeded: UInt(bitPattern: $0)) }
        switch name {
        case kAXWindowCreatedNotification: return element.pid.map { .windowCreated(pid: $0) }
        case kAXFocusedWindowChangedNotification: return element.pid.map { .focusChanged(pid: $0) }
        case kAXApplicationHiddenNotification: return element.pid.map { .appHidden(pid: $0) }
        case kAXApplicationShownNotification: return element.pid.map { .appShown(pid: $0) }
        case kAXUIElementDestroyedNotification: return windowID.map { .destroyed($0) }
        case kAXWindowMovedNotification: return windowID.map { .moved($0) }
        case kAXWindowResizedNotification: return windowID.map { .resized($0) }
        case kAXWindowMiniaturizedNotification: return windowID.map { .minimized($0) }
        case kAXWindowDeminiaturizedNotification: return windowID.map { .deminimized($0) }
        case kAXTitleChangedNotification: return windowID.map { .titleChanged($0) }
        default: return nil
        }
    }
}

private func appObserverCallback(_ observer: AXObserver, _ element: AXUIElement, _ notification: CFString,
                                 _ refcon: UnsafeMutableRawPointer?) {
    guard let event = AppObserver.decode(element, notification as String, refcon) else { return }
    AppObserver.sink?(event)
}
