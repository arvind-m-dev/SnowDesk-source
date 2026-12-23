import AppKit
import ApplicationServices

/// Where the Dock's icon row is right now, so pets can walk along the top of it.
enum DockInfo {
    private static var cache: (rect: CGRect?, at: CFTimeInterval) = (nil, 0)

    /// The visible Dock (icon row) in global Cocoa coordinates, or nil when it's hidden or not at the bottom.
    /// Uses Accessibility when allowed (exact icon row); otherwise estimates from the screen's visible frame.
    static func iconRow() -> CGRect? {
        let now = CACurrentMediaTime()
        if now - cache.at < 0.5 { return cache.rect }
        let r = AXIsProcessTrusted() ? exact() : estimate()
        cache = (r, now)
        return r
    }

    private static func exact() -> CGRect? {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first,
              let primary = NSScreen.screens.first else { return estimate() }
        let app = AXUIElementCreateApplication(dock.processIdentifier)
        var kids: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXChildrenAttribute as CFString, &kids) == .success,
              let list = (kids as? [AXUIElement])?.first else { return estimate() }
        var posRef: CFTypeRef?, sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(list, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(list, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let pv = posRef, let sv = sizeRef else { return estimate() }
        var pos = CGPoint.zero, size = CGSize.zero
        AXValueGetValue(pv as! AXValue, .cgPoint, &pos)
        AXValueGetValue(sv as! AXValue, .cgSize, &size)
        // AX is top-left origin; flip to Cocoa.
        let r = CGRect(x: pos.x, y: primary.frame.height - pos.y - size.height, width: size.width, height: size.height)
        // A hidden Dock sits below the screen; a side Dock is taller than wide.
        guard r.minY > -4, r.width > r.height else { return nil }
        return r
    }

    private static func estimate() -> CGRect? {
        guard let s = NSScreen.screens.first else { return nil }
        let h = s.visibleFrame.minY - s.frame.minY
        guard h > 20 else { return nil }             // auto-hidden or on the side
        let w = min(s.frame.width * 0.62, h * 13)
        return CGRect(x: s.frame.midX - w / 2, y: s.frame.minY + 4, width: w, height: h - 8)
    }
}
