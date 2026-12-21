import AppKit
import ApplicationServices

/// Immutable geometry passed to animation. All coordinates here are in points, not Retina pixels.
enum DesktopSurfaces {
    static let dockID = CGWindowID.max
    static func covers(_ frame: CGRect, windows: [VisibleWindow]) -> Bool {
        windows.contains { $0.id != dockID && $0.rect.contains(frame.insetBy(dx: 2, dy: 2)) }
    }

    private static var last = -TimeInterval.infinity
    private static var exact: CGRect?
    private static var pending = false
    private static let queue = DispatchQueue(label: "SnowDesk.DockRow", qos: .utility)

    static func dock(on frame: CGRect) -> VisibleWindow? {
        guard let screen = NSScreen.screens.first(where: { $0.frame == frame }) else { return nil }
        let now = ProcessInfo.processInfo.systemUptime
        if !pending && now-last > 0.6 {
            last = now
            if UIPerches.allowed, let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first {
                let pid = dock.processIdentifier
                let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
                pending = true
                queue.async {
                    let row = readRow(pid, primaryHeight)
                    DispatchQueue.main.async { pending = false; exact = row }
                }
            } else { exact = nil }
        }
        if let r = exact {
            guard frame.contains(CGPoint(x: r.midX, y: r.midY)), r.width > r.height,
                  r.maxY > frame.minY+16, r.minY < frame.minY+32 else { return nil }
            return VisibleWindow(id: dockID, rect: r)
        }
        let height = screen.visibleFrame.minY - frame.minY
        guard height >= 20 else { return nil }
        let width = min(frame.width * 0.62, height*13)
        return VisibleWindow(id: dockID, rect: CGRect(x: frame.midX-width/2, y: frame.minY,
                                                      width: width, height: height-4))
    }

    private static func readRow(_ pid: pid_t, _ height: CGFloat) -> CGRect? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.12)
        func attribute(_ item: AXUIElement, _ key: String) -> CFTypeRef? {
            var result: CFTypeRef?
            return AXUIElementCopyAttributeValue(item,key as CFString,&result) == .success ? result : nil
        }
        guard let kids = attribute(app,kAXChildrenAttribute) as? [AXUIElement], let row = kids.first,
              let p = attribute(row,kAXPositionAttribute), let s = attribute(row,kAXSizeAttribute),
              CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var pos = CGPoint.zero, size = CGSize.zero
        guard AXValueGetValue(p as! AXValue,.cgPoint,&pos), AXValueGetValue(s as! AXValue,.cgSize,&size) else { return nil }
        return CGRect(x: pos.x,y: height-pos.y-size.height,width: size.width,height: size.height)
    }
}

/// A continuous exposed run on a window or Dock. The anchor moves with the window.
struct CatShelf {
    let id: CGWindowID
    var localX: CGFloat
    let bounds: ClosedRange<CGFloat>

    // A point perch has no walkable width. Re-resolve it on every frame so a
    // moving box carries the kitten and opening the lid releases it.
    weak var gift: PresentEffect?
    var branch: CGPoint?
    var tabOwner: CGWindowID?
    var isProp: Bool { id == 0 }

    func point(_ scene: SnowScene) -> CGPoint? {
        if isProp {
            if let branch {
                guard scene.treeTargets.contains(branch),
                      !scene.visibleWindows.contains(where: { $0.rect.contains(branch) }) else { return nil }
                return branch
            }
            guard let gift, gift.isPerched, !gift.isOpened else { return nil }
            return CGPoint(x:gift.position.x,y:gift.position.y+26)
        }
        guard let w = scene.windows[id], w.visible, let c = w.pile.column(forLocalX: localX),
              w.pile.exposed[c] else { return nil }
        return CGPoint(x: w.rect.minX+localX,y: w.rect.maxY+w.pile.height(at: c))
    }

    static func available(_ scene: SnowScene, clearance: CGFloat) -> [CatShelf] {
        var shelves: [CatShelf] = []
        for w in scene.visibleWindows where w.rect.maxY + clearance < scene.size.height - scene.safeTop {
            let owner = scene.windowOrder.first(where:{ $0.id == w.id })?.tabOwner
            if owner != nil && !UIPerches.tabs { continue }
            var start: Int?
            for i in 0...w.pile.count {
                if i < w.pile.count && w.pile.exposed[i] {
                    if start == nil { start = i }
                } else if let first = start {
                    let lo = CGFloat(first)*Pile.colW + clearance*0.28
                    let hi = min(w.rect.width,CGFloat(i)*Pile.colW) - clearance*0.28
                    if hi > lo+8 {
                        shelves.append(CatShelf(id: w.id,localX: (lo+hi)/2,bounds: lo...hi,tabOwner:owner))
                    }
                    start = nil
                }
            }
        }
        return shelves
    }
}

/// Track just the AX controls that can hold snow. Element identity survives a window move.
/// NSAccessibility geometry is captured off-thread by UIPerches. No labels or page text are read.
final class ControlSurfaces {
    private struct Entry {
        let id: CGWindowID
        let element: AXUIElement?
        let tab: Bool
        let individual: Bool
        let owner: CGWindowID
        let relative: CGRect
    }
    private var entries: [Entry] = []
    var individualTabs: Set<CGWindowID> { Set(entries.filter { $0.individual }.map(\.id)) }
    private var nextID = CGWindowID.max-2
    private var refreshAt: TimeInterval = 0

    // Without AX, only estimate the continuous lower edge of a toolbar.
    // Do not invent individual tabs or interact with another application.
    private static let toolbarApps: Set<String> = [
        "com.apple.Safari","com.apple.SafariTechnologyPreview","com.google.Chrome",
        "com.microsoft.edgemac","org.mozilla.firefox","com.brave.Browser","com.apple.finder",
        "com.microsoft.VSCode","com.todesktop.230313mzl4w4u92","com.openai.codex"
    ]

    func merge(_ windows: [VisibleWindow],frame: CGRect,time: TimeInterval,
               cats: Bool, safeTop: CGFloat) -> [VisibleWindow] {
        let tabs = cats && UIPerches.tabs
        guard UIPerches.wanted || tabs else { entries.removeAll(); return windows }
        if time >= refreshAt {
            refreshAt = time + (UIPerches.wanted || UIPerches.precise ? 0.24 : 0.6)
            let active = windows.filter { $0.rect.intersects(frame) }
            let spots = UIPerches.spots(in:active,forCats:tabs)
            var fresh: [Entry] = []
            // Individual tabs must be ahead of the enclosing bar so that they
            // own the snow that falls when the tab disappears.
            let individuals = ["AXTab","AXRadioButton"]
            let ordered = spots.filter { individuals.contains($0.role) } + spots.filter { !individuals.contains($0.role) }
            for spot in ordered {
                guard let parent = active.first(where:{ $0.id == spot.windowID }) else { continue }
                let width = spot.maxX-spot.minX, height = spot.top-spot.bottom
                let bar = ["AXTab","AXTabBar","AXTabGroup","AXRadioButton","AXToolbar"].contains(spot.role)
                let sidebar = ["AXScrollArea","AXSidebar","AXOutline","AXGroup","AXList"].contains(spot.role) &&
                    height > 155 && width < parent.rect.width*0.46 && height > width
                let box = ["AXSheet","AXDialog","AXPopover","AXTextArea","AXTextField","AXComboBox","AXBox","AXList","AXTable"].contains(spot.role)
                    || (spot.role == "AXGroup" && height > 55 && width < parent.rect.width*0.8)
                guard (bar || sidebar || box), width >= 36, height > 5 else { continue }
                if !UIPerches.wanted && !bar { continue }
                if bar && (height > 110 || (spot.role == "AXRadioButton" && parent.rect.maxY-spot.top > 125)) { continue }
                // If the top edge is flush with the menu bar, use the lower
                // toolbar seam so the ears and hat stay inside the safe area.
                let top = bar ? min(spot.top,frame.maxY-safeTop-66) : spot.top
                guard top > parent.rect.minY+12 else { continue }
                let rect = CGRect(x:spot.minX-parent.rect.minX,y:top-parent.rect.minY-height,width:width,height:height)
                let old = entries.first { $0.owner == parent.id && $0.element.map { CFEqual($0,spot.element) } == true }
                if old == nil { nextID &-= 1 }
                fresh.append(Entry(id:old?.id ?? nextID,element:spot.element,tab:bar,individual:spot.role == "AXTab",owner:parent.id,relative:rect))
                if fresh.count >= 32 { break }
            }
            if tabs {
                for parent in active.prefix(4) where parent.pid > 0 && parent.rect.width > 350 && parent.rect.height > 210 {
                    guard !fresh.contains(where:{ $0.owner == parent.id && $0.tab }),
                          let app = NSRunningApplication(processIdentifier:parent.pid)?.bundleIdentifier,
                          Self.toolbarApps.contains(app) else { continue }
                    let old = entries.first { $0.owner == parent.id && $0.element == nil }
                    if old == nil { nextID &-= 1 }
                    let r = CGRect(x:10,y:parent.rect.height-78,width:parent.rect.width-20,height:10)
                    fresh.append(Entry(id:old?.id ?? nextID,element:nil,tab:true,individual:false,owner:parent.id,relative:r))
                }
            }
            entries = fresh
        }
        guard !entries.isEmpty else { return windows }
        var result: [VisibleWindow] = []
        for window in windows {
            for entry in entries where entry.owner == window.id {
                let rect = entry.relative.offsetBy(dx:window.rect.minX,dy:window.rect.minY)
                if window.rect.contains(rect) { result.append(VisibleWindow(id:entry.id,rect:rect,tabOwner:entry.tab ? window.id : nil)) }
            }
            result.append(window)
        }
        return result
    }
}
