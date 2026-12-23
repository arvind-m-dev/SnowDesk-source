import AppKit
import ApplicationServices

/// A ledge inside an app window (a button, row, toolbar, divider...) where a bird can sit or a bat can hang.
/// Coordinates are global Cocoa (origin bottom-left of the main screen).
struct UISpot {
    let windowID: CGWindowID
    let element: AXUIElement
    let role: String
    let minX: CGFloat
    let maxX: CGFloat
    let top: CGFloat
    let bottom: CGFloat
}

/// Finds ledges inside other apps' windows using the Accessibility API (needs the user's permission).
/// Results are cached per window and refreshed in the background, so the scene never waits on another app.
enum UIPerches {
    static var wanted: Bool {
        get { UserDefaults.standard.bool(forKey: "birdsOnUI") }
        set { UserDefaults.standard.set(newValue, forKey: "birdsOnUI") }
    }
    static var tabs: Bool { UserDefaults.standard.object(forKey:"catClimbTabs") as? Bool ?? true }
    static var precise: Bool { UserDefaults.standard.bool(forKey:"catExactTabs") }
    static var allowed: Bool { wanted && AXIsProcessTrusted() }
    static var trusted: Bool { AXIsProcessTrusted() }

    /// Shows the system prompt (System Settings › Privacy & Security › Accessibility).
    @discardableResult
    static func requestAccess() -> Bool {
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    }

    private static let queue = DispatchQueue(label: "snowdesk.uiperches", qos: .utility)
    private static var cache: [CGWindowID: (time: Date, rect: CGRect, spots: [UISpot])] = [:]
    private static var pending = Set<CGWindowID>()
    private static var nextScan: TimeInterval = 0

    /// Cached ledges for these windows (front-most first); stale ones are refreshed for next time.
    static func spots(in windows: [VisibleWindow], forCats: Bool = false) -> [UISpot] {
        guard (wanted || (forCats && tabs && precise)), trusted else { return [] }
        var out: [UISpot] = []
        let now = Date()
        let primaryH = NSScreen.screens.first?.frame.height ?? 0      // read on the main thread
        let tabsOnly = !wanted
        let uptime = ProcessInfo.processInfo.systemUptime
        var candidate: VisibleWindow?
        var oldest = Date.distantFuture
        for (index,w) in windows.lazy.filter({ $0.pid > 0 }).prefix(4).enumerated() {
            if let c = cache[w.id], c.rect.size == w.rect.size {
                let dx = w.rect.minX-c.rect.minX, dy = w.rect.minY-c.rect.minY
                if dx == 0 && dy == 0 { out += c.spots }
                else {
                    out += c.spots.map {
                        UISpot(windowID:w.id,element:$0.element,role:$0.role,minX:$0.minX+dx,maxX:$0.maxX+dx,
                               top:$0.top+dy,bottom:$0.bottom+dy)
                    }
                }
            }
            // The foreground tab strip needs the fastest close detection.
            let interval = tabsOnly && index > 0 ? 1.6 : 0.72
            let stale = cache[w.id].map { now.timeIntervalSince($0.time) > ($0.spots.isEmpty ? 4 : interval) || $0.rect.size != w.rect.size } ?? true
            // Stagger scans after a Space change. New windows go first,
            // then rotate through the oldest cached windows without starving any.
            let last = cache[w.id]?.time ?? Date.distantPast
            if stale && last < oldest && !pending.contains(w.id) {
                candidate = w
                oldest = last
            }
        }
        if let w = candidate, uptime >= nextScan, pending.isEmpty {
            nextScan = uptime + 0.18
            pending.insert(w.id)
            queue.async {
                let found = scan(w, primaryH: primaryH, tabsOnly:tabsOnly)
                DispatchQueue.main.async {
                    cache[w.id] = (Date(), w.rect, found)
                    pending.remove(w.id)
                }
            }
        }
        cache = cache.filter { now.timeIntervalSince($0.value.time) < 30 }
        return out
    }

    private static let roles: Set<String> = [
        "AXSheet", "AXDialog", "AXPopover", "AXBox", "AXTab", "AXRadioButton", "AXTabBar", "AXSplitGroup", "AXSidebar", "AXRow", "AXCell", "AXGroup", "AXSplitter", "AXToolbar", "AXButton", "AXPopUpButton", "AXMenuButton",
        "AXTextField", "AXTextArea", "AXScrollArea", "AXTabGroup", "AXImage", "AXTable", "AXOutline", "AXList",
        "AXStaticText", "AXHeading", "AXCheckBox", "AXRadioButton", "AXSlider", "AXLink", "AXComboBox", "AXSegmentedControl",
    ]

    private static func attr(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }

    /// Frame in AX coordinates (top-left origin).
    private static let geometry = [kAXPositionAttribute, kAXSizeAttribute] as CFArray
    private static func frame(_ e: AXUIElement) -> CGRect? {
        // Request both parts of the frame in a single round trip.
        var values: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(e,geometry,[],&values) == .success,
              let pair = values as? [AnyObject], pair.count == 2 else { return nil }
        let p = pair[0], s = pair[1]
        guard
              CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var pt = CGPoint.zero, sz = CGSize.zero
        AXValueGetValue(p as! AXValue, .cgPoint, &pt)
        AXValueGetValue(s as! AXValue, .cgSize, &sz)
        return CGRect(origin: pt, size: sz)
    }

    /// Walks one window's element tree (bounded) and collects ledges.
    private static func scan(_ w: VisibleWindow, primaryH: CGFloat, tabsOnly: Bool) -> [UISpot] {
        let deadline = ProcessInfo.processInfo.systemUptime + 0.35
        let app = AXUIElementCreateApplication(w.pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        // The window in AX coordinates, to match against.
        let want = CGRect(x: w.rect.minX, y: primaryH - w.rect.maxY, width: w.rect.width, height: w.rect.height)
        guard let wins = attr(app, kAXWindowsAttribute) as? [AXUIElement],
              let win = wins.first(where: { frame($0).map { abs($0.minX - want.minX) < 6 && abs($0.minY - want.minY) < 6 && abs($0.width - want.width) < 6 } ?? false })
        else { return [] }

        var spots: [UISpot] = []
        var seen = Set<String>()
        var visited = Set<AXUIElement>()
        var budget = tabsOnly ? 250 : 700
        func visit(_ e: AXUIElement, depth: Int, inTabs: Bool = false) {
            guard ProcessInfo.processInfo.systemUptime < deadline, budget > 0, depth < 14, spots.count < 160 else { return }
            guard visited.insert(e).inserted else { return }
            budget -= 1
            guard var role = attr(e, kAXRoleAttribute) as? String else { return }
            if role == "AXWebArea" && tabsOnly { return }
            if role == "AXRadioButton" || role == "AXButton" {
                let subrole = attr(e,kAXSubroleAttribute) as? String
                if subrole == "AXTabButton" || (inTabs && role == "AXRadioButton") { role = "AXTab" }
                else if tabsOnly { return }
            }
            let bar = ["AXTab","AXTabGroup","AXTabBar","AXToolbar","AXRadioButton"].contains(role)
            if (bar || !tabsOnly), roles.contains(role), let f = frame(e),
               f.width >= 30, f.height >= 3, f.width <= want.width + 2,
               f.minY >= want.minY + (bar ? -2 : 2), f.minY < want.maxY - 8, f.minX >= want.minX - 2, f.maxX <= want.maxX + 2 {
                let key = "\(role)-\(Int(f.minY))-\(Int(f.minX))-\(Int(f.width))"
                if seen.insert(key).inserted {
                    spots.append(UISpot(windowID: w.id, element: e, role: role, minX: f.minX + 6, maxX: f.maxX - 6,
                                        top: primaryH - f.minY, bottom: primaryH - f.maxY))
                }
            }
            if role == "AXTabGroup" || role == "AXTabBar",
               let tabs = attr(e, "AXTabs") as? [AXUIElement] {
                for tab in tabs.prefix(40) { visit(tab, depth:depth+1,inTabs:true) }
            }
            if tabsOnly && ["AXTab","AXButton","AXRadioButton","AXTextField","AXStaticText","AXImage","AXMenuButton"].contains(role) { return }
            guard let kids = attr(e, kAXChildrenAttribute) as? [AXUIElement] else { return }
            for k in kids.prefix(60) { visit(k, depth: depth + 1, inTabs:inTabs || role == "AXTabGroup" || role == "AXTabBar") }
        }
        visit(win, depth: 0)
        return spots
    }
}
