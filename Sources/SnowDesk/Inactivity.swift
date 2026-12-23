import AppKit

struct Inactivity {
    private var reasons: Set<Notification.Name> = []
    var paused: Bool { !reasons.isEmpty }

    mutating func receive(_ name: Notification.Name) {
        switch name {
        case NSWorkspace.screensDidWakeNotification:
            reasons.remove(NSWorkspace.screensDidSleepNotification)
        case NSWorkspace.sessionDidBecomeActiveNotification:
            reasons.remove(NSWorkspace.sessionDidResignActiveNotification)
        case Notification.Name("com.apple.screenIsUnlocked"):
            reasons.remove(Notification.Name("com.apple.screenIsLocked"))
        default: reasons.insert(name)
        }
    }
}
