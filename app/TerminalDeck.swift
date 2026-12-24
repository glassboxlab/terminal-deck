// Terminal Deck: live thumbnails of all your terminals, on the edge of the screen. It hides behind a small tab
// and slides out when the mouse touches it. Drag it to another edge and it snaps there. The Terminal windows
// can have any size and place. The page inside comes from the small server in Contents/Resources.
import Cocoa
import WebKit

final class DeckWebView: WKWebView {
    // one click is enough even while Terminal is the active app
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// The title row: the deck is dragged by it.
final class GripView: NSView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
}

final class DeckWindow: NSWindow {
    override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r }      // it may slide past an edge
    override var canBecomeKey: Bool { true }
}

/// The tab: a dark tongue with a glowing prompt, rounded where it sticks out.
final class TabView: NSView {
    var side = Side.left
    override func draw(_ dirty: NSRect) {
        let r: CGFloat = 11, b = bounds
        // drawn larger than the view, so the corners on the screen's edge fall outside
        var box = b.insetBy(dx: 0.75, dy: 0.75)
        switch side {
        case .left: box.origin.x -= r; box.size.width += r
        case .right: box.size.width += r
        case .top: box.size.height += r
        case .bottom: box.origin.y -= r; box.size.height += r
        }
        let path = NSBezierPath(roundedRect: box, xRadius: r, yRadius: r)
        NSGradient(starting: NSColor(srgbRed: 0.12, green: 0.13, blue: 0.20, alpha: 0.97),
                   ending: NSColor(srgbRed: 0.05, green: 0.055, blue: 0.09, alpha: 0.97))!.draw(in: path, angle: -90)
        NSColor(srgbRed: 0.56, green: 0.64, blue: 1, alpha: 0.55).setStroke()
        path.lineWidth = 1
        path.stroke()

        let blue = NSColor(srgbRed: 0.58, green: 0.67, blue: 1, alpha: 1), violet = NSColor(srgbRed: 0.78, green: 0.60, blue: 1, alpha: 1)
        let c = NSPoint(x: b.midX, y: b.midY), up = b.height > b.width
        let glow = NSShadow()
        glow.shadowColor = blue.withAlphaComponent(0.9)
        glow.shadowBlurRadius = 5
        NSGraphicsContext.saveGraphicsState()
        glow.set()
        let arrow = NSBezierPath()
        let a = up ? NSPoint(x: c.x, y: c.y + 6) : NSPoint(x: c.x - 7, y: c.y)
        arrow.move(to: NSPoint(x: a.x - 2.6, y: a.y + 4.6))
        arrow.line(to: NSPoint(x: a.x + 2.6, y: a.y))
        arrow.line(to: NSPoint(x: a.x - 2.6, y: a.y - 4.6))
        arrow.lineWidth = 2.2
        arrow.lineCapStyle = .round
        arrow.lineJoinStyle = .round
        blue.setStroke()
        arrow.stroke()
        violet.setFill()
        let bar = up ? NSRect(x: c.x - 4, y: c.y - 9, width: 8, height: 2.4) : NSRect(x: c.x + 1, y: c.y - 5.2, width: 9, height: 2.4)
        NSBezierPath(roundedRect: bar, xRadius: 1.2, yRadius: 1.2).fill()
        NSGraphicsContext.restoreGraphicsState()
    }
}

enum Side: String { case left, right, top, bottom }

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, WKNavigationDelegate, WKScriptMessageHandler {
    let key = UUID().uuidString + UUID().uuidString     // the server answers only to this
    var port = 0
    var window: NSWindow!
    var web: DeckWebView!
    let glass = NSVisualEffectView()
    let grip = GripView()
    var server: Process?

    func applicationDidFinishLaunching(_ note: Notification) {
        buildMenu()
        window = DeckWindow(contentRect: NSRect(x: 0, y: 0, width: 250, height: 600),
                              styleMask: [.borderless, .resizable], backing: .buffered, defer: false)
        window.title = "Terminals"
        window.isOpaque = false
        window.backgroundColor = .clear
        window.minSize = NSSize(width: 190, height: 150)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.level = .floating
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.hasShadow = true
        let conf = WKWebViewConfiguration()
        conf.userContentController.add(self, name: "deck")
        web = DeckWebView(frame: .zero, configuration: conf)
        web.navigationDelegate = self
        web.setValue(false, forKey: "drawsBackground")
        glass.material = .hudWindow
        glass.blendingMode = .behindWindow
        glass.state = .active
        web.autoresizingMask = [.width, .height]
        web.wantsLayer = true
        web.layer?.masksToBounds = true
        glass.addSubview(web)
        glass.addSubview(grip)
        window.contentView = glass
        startFollowing()
        startServer()
        #if SELFTEST
        selfTest()
        #endif
    }

    #if SELFTEST
    func selfTest() {
        func log(_ s: String) { FileHandle.standardError.write((s + "\n").data(using: .utf8)!) }
        func show(_ s: String) { log("\(s): \(shown ? "OUT" : "hidden") \(side) drawer \(braces(list)) slot \(braces(slot)) terminal \(frontTerminal().map { braces($0.1) } ?? "none")") }
        var steps: [(Double, () -> Void)] = []
        func next() { if !steps.isEmpty { let (d, f) = steps.removeFirst(); DispatchQueue.main.asyncAfter(deadline: .now() + d) { f(); next() } } }
        func at(_ d: Double, _ f: @escaping () -> Void) { steps.append((d, f)) }
        testMouse = CGPoint(x: 700, y: 450); testDown = false
        if ProcessInfo.processInfo.environment["DECK_TEST"] == "sizes" {       // opens two windows of its own
            var a = 0, b = 0
            let was = own
            func open(_ r: String) -> Int {
                tell("do script \"\"")
                usleep(500_000)
                let id = Int(tell("get id of front window")?.int32Value ?? 0)
                tell("set bounds of window id \(id) to \(r)")
                return id
            }
            func both(_ s: String) { log("\(s): A \(bounds(of: a).map(braces) ?? "-") B \(bounds(of: b).map(braces) ?? "-") front \(termID == a ? "A" : termID == b ? "B" : "?") slot \(braces(slot))") }
            func pick(_ id: Int) { let tty = tell("get tty of selected tab of window id \(id)")?.stringValue ?? ""; web.evaluateJavaScript("pollTerms().then(()=>pickTerm('\((tty as NSString).lastPathComponent)'));0") }
            at(3) { self.setOwn(true); a = open("{300, 100, 900, 500}") }
            at(1) { b = open("{500, 200, 1300, 800}") }
            at(1.5) { both("two sizes"); pick(a) }
            at(3) { both("picked A"); pick(b) }
            at(3) { both("picked B"); self.larger() }
            at(1.5) { both("B larger"); self.web.evaluateJavaScript("S.marks=new Set([S.term,S.terms.find(t=>t.tty!==S.term&&t.exact).tty]);chooseLayout('two');0") }
            at(3) { both("side by side"); self.web.evaluateJavaScript("chooseLayout('one');0") }
            at(3) { both("one again"); self.tell("close window id \(a)\nclose window id \(b)"); self.setOwn(was) }
            at(1) { NSApp.terminate(nil) }
            next()
            return
        }
        at(3) { show("first look"); self.fill() }
        at(1.5) { show("left alone"); self.testMouse = CGPoint(x: self.slot.minX, y: 450) }
        at(0.8) { show("mouse at left edge"); self.testMouse = CGPoint(x: 700, y: 450) }
        at(1) { show("mouse away") }
        let goals: [(CGPoint, CGPoint)] = [(CGPoint(x: 1480, y: 500), CGPoint(x: 1494, y: 450)), (CGPoint(x: 700, y: 60), CGPoint(x: 748, y: 40)),
                                           (CGPoint(x: 700, y: 890), CGPoint(x: 748, y: 912)), (CGPoint(x: 20, y: 450), CGPoint(x: 0, y: 450))]
        for (to, edge) in goals {
            at(0.1) { self.reveal() }
            at(0.4) { self.testDown = true; self.testMouse = to; self.window.setFrame(self.cocoa(self.home.offsetBy(dx: 60, dy: 40)), display: true) }
            at(0.2) { self.testDown = false }
            at(0.6) { show("dropped at \(to)"); self.testMouse = CGPoint(x: 700, y: 450) }
            at(1) { show("  away"); self.testMouse = edge }
            at(0.6) { show("  edge touched"); self.testMouse = CGPoint(x: 700, y: 450) }
            at(0.9) {}
        }
        at(0.1) { self.smaller(); self.smaller() }
        at(0.8) { self.reveal() }
        at(0.4) { show("smaller x2"); self.tell("set bounds of window id \(self.termID) to {500, 200, 1200, 700}") }
        at(0.8) { show("terminal moved by hand"); self.fill() }
        at(0.8) { show("fill"); NSApp.terminate(nil) }
        next()
    }
    #endif

    func startServer() {
        let dir = Bundle.main.resourcePath ?? ".", p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        p.arguments = ["-B", dir + "/server.py"]
        p.environment = ProcessInfo.processInfo.environment.merging(["TERMINAL_DECK_KEY": key]) { $1 }
        p.standardOutput = out
        p.terminationHandler = { [weak self] _ in DispatchQueue.main.async { self?.failed() } }
        out.fileHandleForReading.readabilityHandler = { [weak self] h in
            let data = h.availableData
            if data.isEmpty { h.readabilityHandler = nil; return }          // the server ended
            let words = (String(data: data, encoding: .utf8) ?? "").split(whereSeparator: { $0.isWhitespace })
            guard words.count >= 2, words[0] == "PORT", let n = Int(words[1]) else { return }
            h.readabilityHandler = nil
            DispatchQueue.main.async { self?.port = n; self?.load() }
        }
        do { try p.run(); server = p } catch { failed() }
    }
    func failed() {
        port = 0
        web.loadHTMLString("<body style='font:13px -apple-system;padding:34px 16px;color:#ccd'>The deck could not start. It needs "
            + "Apple's command line tools:<br><br><code>xcode-select --install</code></body>", baseURL: nil)
    }
    func load() { web.load(URLRequest(url: URL(string: "http://127.0.0.1:\(port)/?k=\(key)")!)) }

    // ------------------------------------------------------------ places
    // `slot` is where the terminals are, in the top-left coordinates that AppleScript and CGWindowList use. One
    // terminal fills it, or several share it; the others wait behind. The drawer belongs to the screen.
    // With `own` on, every terminal keeps its own size and place, and `slot` is just where the front one is.
    var own = false
    var before: [Int: CGRect] = [:]        // where the windows of a layout were before it
    var slot = CGRect.zero
    var seenTerm = CGRect.zero
    var termID = 0
    var known: [Int: Bool] = [:]
    var quietUntil = Date.distantPast      // terminal changes until then are our own
    var dirtySince: Date?
    var tick = 0

    // Several at once: every window of the layout and its place inside the slot, from 0 to 1.
    struct Tile { let id: Int; var part: CGRect; var seen: CGRect }
    var tiles: [Tile] = []

    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        guard let d = m.body as? [String: Any] else { return }
        if let z = d["zoom"] as? String { z == "larger" ? larger() : smaller() }
        if let on = d["own"] as? Bool { setOwn(on) }
        if let list = d["tiles"] as? [[Double]] {
            if own && tiles.isEmpty && !list.isEmpty { slot = free }        // a layout gets the whole screen
            for w in d["was"] as? [[Double]] ?? [] where w.count == 5 && before[Int(w[0])] == nil {
                before[Int(w[0])] = CGRect(x: w[1], y: w[2], width: w[3] - w[1], height: w[4] - w[2])
            }
            if list.isEmpty {
                if own && !before.isEmpty {
                    tell(before.map { "try\nset bounds of window id \($0.key) to \(braces($0.value))\nend try" }.joined(separator: "\n"))
                }
                before = [:]
            }
            tiles = list.filter { $0.count == 5 }.map { t in
                let r = CGRect(x: t[1], y: t[2], width: t[3] - t[1], height: t[4] - t[2])
                return Tile(id: Int(t[0]), part: part(r), seen: .zero)
            }
            termID = 0
            quietUntil = Date().addingTimeInterval(0.4)
            dirtySince = Date()
        }
    }
    func part(_ r: CGRect) -> CGRect {
        CGRect(x: (r.minX - slot.minX) / slot.width, y: (r.minY - slot.minY) / slot.height, width: r.width / slot.width, height: r.height / slot.height)
    }
    func place(_ p: CGRect) -> CGRect {
        CGRect(x: slot.minX + p.minX * slot.width, y: slot.minY + p.minY * slot.height, width: p.width * slot.width, height: p.height * slot.height)
    }
    func moveTerminals() {
        if tiles.isEmpty {
            if termID != 0 { tell("set bounds of window id \(termID) to \(braces(slot))") }
        } else {
            tell(tiles.map { "try\nset bounds of window id \($0.id) to \(braces(place($0.part)))\nend try" }.joined(separator: "\n"))
        }
    }
    func bounds(of id: Int) -> CGRect? {
        guard let w = (CGWindowListCopyWindowInfo([.optionIncludingWindow], CGWindowID(id)) as? [[String: Any]])?.first,
              let d = w[kCGWindowBounds as String] as? NSDictionary else { return nil }
        return CGRect(dictionaryRepresentation: d)
    }
    /// A window of the layout that was moved by hand keeps its new place inside the whole.
    func followTiles(_ now: Date) {
        for i in tiles.indices {
            guard let b = bounds(of: tiles[i].id) else { continue }
            if now >= quietUntil, tiles[i].seen != .zero, b != tiles[i].seen { tiles[i].part = part(b) }
            tiles[i].seen = b
        }
    }

    var flip: CGFloat { NSScreen.screens.first?.frame.maxY ?? 0 }
    func topLeft(_ r: NSRect) -> CGRect { CGRect(x: r.minX, y: flip - r.maxY, width: r.width, height: r.height) }
    var list: CGRect {
        get { topLeft(window.frame) }
        set { window.setFrame(NSRect(x: newValue.minX, y: flip - newValue.maxY, width: newValue.width, height: newValue.height), display: true) }
    }
    var screen: NSScreen {
        let c = NSPoint(x: slot.midX, y: flip - slot.midY)
        return NSScreen.screens.first { $0.frame.contains(c) } ?? NSScreen.main ?? NSScreen.screens[0]
    }
    var stage: CGRect { topLeft(screen.visibleFrame) }
    /// The screen without a pinned drawer.
    var free: CGRect {
        var s = stage
        if pinned {
            switch side {
            case .left: s.origin.x += room; s.size.width -= room
            case .right: s.size.width -= room
            case .top: s.origin.y += room; s.size.height -= room
            case .bottom: s.size.height -= room
            }
        }
        return s
    }
    func setOwn(_ on: Bool) {
        own = on
        UserDefaults.standard.set(on, forKey: "ownSize")
        ownItem.state = on ? .on : .off
        tellStage()
        if !on { slotChanged() }                     // they line up with the front one again
    }
    @objc func toggleOwn() { setOwn(!own) }
    lazy var ownItem = NSMenuItem(title: "Every Terminal Keeps Its Own Size", action: #selector(toggleOwn), keyEquivalent: "e")

    @discardableResult
    func tell(_ body: String) -> NSAppleEventDescriptor? {
        var err: NSDictionary?
        let r = NSAppleScript(source: "with timeout of 3 seconds\ntell application id \"com.apple.Terminal\"\n\(body)\nend tell\nend timeout")?
            .executeAndReturnError(&err)
        return err == nil ? r : nil
    }
    func braces(_ r: CGRect) -> String { "{\(Int(r.minX)), \(Int(r.minY)), \(Int(r.maxX)), \(Int(r.maxY))}" }

    /// The front Terminal window that holds a shell (not its Settings window), read without any permission.
    func frontTerminal() -> (Int, CGRect)? {
        let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        for w in all where w[kCGWindowOwnerName as String] as? String == "Terminal" && w[kCGWindowLayer as String] as? Int == 0 {
            guard let id = w[kCGWindowNumber as String] as? Int, let d = w[kCGWindowBounds as String] as? NSDictionary,
                  let b = CGRect(dictionaryRepresentation: d), b.height > 60 else { continue }
            if known[id] == nil { known[id] = tell("get tty of selected tab of window id \(id)") != nil }
            if known[id] == true { return (id, b) }
        }
        return nil
    }

    func startFollowing() {
        let d = UserDefaults.standard
        side = Side(rawValue: d.string(forKey: "side") ?? "") ?? .left
        pinned = d.bool(forKey: "pinned")
        own = d.bool(forKey: "ownSize")
        let s = stage                                // a comfortable size to begin with; any other is remembered
        slot = CGRect(x: s.minX + s.width * 0.16, y: s.minY + s.height * 0.08, width: s.width * 0.68, height: s.height * 0.8).integral
        if let v = d.array(forKey: "slot") as? [Double], v.count == 4, v[2] > 300, v[3] > 200 {
            let r = CGRect(x: v[0], y: v[1], width: v[2], height: v[3])
            if NSScreen.screens.contains(where: { topLeft($0.frame).insetBy(dx: -4, dy: -4).contains(r) }) { slot = r }
        }
        let t = Timer(timeInterval: 0.04, repeats: true) { [weak self] _ in self?.follow() }
        RunLoop.main.add(t, forMode: .common)        // also while a window is being dragged
    }

    // ------------------------------------------------------------ the drawer
    var side = Side.left
    var pinned = false                     // pinned: always out
    var shown = false, animating = false, armed = false, dragging = false
    var home = CGRect.zero                 // where the drawer was put; anywhere else means someone drags it
    var hotSince: Date?, awaySince: Date?
    var handle: NSWindow?
    var slider: Timer?
    var testMouse: CGPoint?, testDown: Bool?

    var mouse: CGPoint { testMouse ?? CGPoint(x: NSEvent.mouseLocation.x, y: flip - NSEvent.mouseLocation.y) }
    var mouseDown: Bool { testDown ?? (NSEvent.pressedMouseButtons & 1 == 1) }
    var upright: Bool { side == .left || side == .right }
    var thickness: CGFloat {
        get {
            let v = CGFloat(UserDefaults.standard.double(forKey: upright ? "width" : "height"))
            return v >= 150 ? v : upright ? 260 : 190
        }
        set { UserDefaults.standard.set(Double(newValue), forKey: upright ? "width" : "height") }
    }
    var ours: Bool {
        if testDown != nil { return true }
        let id = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        return id == "com.apple.Terminal" || id == Bundle.main.bundleIdentifier
    }

    let gap: CGFloat = 8                   // only at the bottom, above the Dock; the other edges are touched
    var room: CGFloat { side == .bottom ? thickness + gap : thickness }

    /// Only a corner that touches no edge of the screen is round.
    func shape() {
        let r: CGFloat = 12, b = glass.bounds
        let round: CACornerMask = side == .left ? .layerMaxXMinYCorner : side == .right ? .layerMinXMinYCorner : []
        let hole = NSImage(size: NSSize(width: 3 * r, height: 3 * r), flipped: false) { box in
            // larger than the image, so that the other corners fall outside
            let path = NSRect(x: self.side == .left ? -r : 0, y: 0, width: box.width + r, height: box.height + r)
            (round.isEmpty ? NSBezierPath(rect: box) : NSBezierPath(roundedRect: path, xRadius: r, yRadius: r)).fill()
            return true
        }
        hole.capInsets = NSEdgeInsets(top: r, left: r, bottom: r, right: r)
        hole.resizingMode = .stretch
        glass.maskImage = hole
        web.layer?.cornerRadius = round.isEmpty ? 0 : r
        // the web view counts from the top
        web.layer?.maskedCorners = web.isFlipped ? (side == .left ? .layerMaxXMaxYCorner : .layerMinXMaxYCorner) : round
        grip.frame = NSRect(x: 0, y: b.height - 28, width: upright ? b.width : 236, height: 28)
        grip.autoresizingMask = upright ? [.width, .minYMargin] : [.minYMargin]
        window.invalidateShadow()
    }

    /// Along one edge of the screen, over whatever is there.
    func drawerFrame() -> CGRect {
        let t = room, s = stage, r: CGRect
        switch side {
        case .left: r = CGRect(x: s.minX, y: s.minY, width: t, height: s.height)
        case .right: r = CGRect(x: s.maxX - t, y: s.minY, width: t, height: s.height)
        case .top: r = CGRect(x: s.minX, y: s.minY, width: s.width, height: t)
        case .bottom: r = CGRect(x: s.minX, y: s.maxY - t, width: s.width, height: t)
        }
        // macOS leaves one point free under the menu bar: go up to it
        let up: CGFloat = side == .bottom ? 0 : 1
        return CGRect(x: r.minX, y: r.minY - up, width: r.width, height: r.height - gap + up)
    }
    func tucked(_ r: CGRect) -> CGRect {
        switch side {
        case .left: return r.offsetBy(dx: -40, dy: 0)
        case .right: return r.offsetBy(dx: 40, dy: 0)
        case .top: return r.offsetBy(dx: 0, dy: -30)
        case .bottom: return r.offsetBy(dx: 0, dy: 30)
        }
    }
    func cocoa(_ r: CGRect) -> NSRect { NSRect(x: r.minX, y: flip - r.maxY, width: r.width, height: r.height) }

    /// Our own animation: the system's can still be writing frames when the next move begins.
    func slide(to r: CGRect, alpha: CGFloat, then done: @escaping () -> Void = {}) {
        slider?.invalidate()
        animating = true
        let from = list, a0 = window.alphaValue, t0 = Date()
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] timer in
            guard let self = self else { return }
            let p = min(1, Date().timeIntervalSince(t0) / 0.16), e = CGFloat(1 - (1 - p) * (1 - p))
            func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { p == 1 ? b : (a + (b - a) * e).rounded() }
            self.window.alphaValue = a0 + (alpha - a0) * e
            self.window.setFrame(self.cocoa(CGRect(x: mix(from.minX, r.minX), y: mix(from.minY, r.minY),
                                                   width: mix(from.width, r.width), height: mix(from.height, r.height))), display: true)
            if p == 1 { timer.invalidate(); self.animating = false; done() }
        }
        slider = t
        RunLoop.main.add(t, forMode: .common)
    }
    func reveal() {
        web.evaluateJavaScript("setSide('\(side.rawValue)')")
        home = drawerFrame()
        awaySince = nil
        if !shown {
            shown = true
            armed = false
            window.alphaValue = 0
            window.setFrame(cocoa(tucked(home)), display: true)
            window.orderFrontRegardless()
        }
        handle?.orderOut(nil)
        shape()
        slide(to: home, alpha: 1)
    }
    func conceal() {
        guard shown else { return }
        shown = false
        hotSince = nil
        slide(to: tucked(home), alpha: 0) { if !self.shown { self.window.orderOut(nil) } }
    }
    /// Pinned next to the terminals: they give up the room the drawer needs.
    func makeRoom() {
        let t = room, s = stage
        switch side {
        case .left: let d = s.minX + t - slot.minX; if d > 0 { slot.origin.x += d; slot.size.width -= d }
        case .right: let d = slot.maxX - (s.maxX - t); if d > 0 { slot.size.width -= d }
        case .top: let d = s.minY + t - slot.minY; if d > 0 { slot.origin.y += d; slot.size.height -= d }
        case .bottom: let d = slot.maxY - (s.maxY - t); if d > 0 { slot.size.height -= d }
        }
        slotChanged()
    }
    func slotChanged() {
        moveTerminals()
        quietUntil = Date().addingTimeInterval(0.25)
        dirtySince = Date()
    }

    /// The side of the screen the mouse is nearest to.
    func nearestSide(_ m: CGPoint) -> Side {
        let s = stage, x = (m.x - s.minX) / s.width, y = (m.y - s.minY) / s.height
        return [(x, Side.left), (1 - x, .right), (y, .top), (1 - y, .bottom)].min { $0.0 < $1.0 }!.1
    }

    /// The mouse is on the tab or pushed against the deck's edge of the screen.
    func touching(_ m: CGPoint) -> Bool {
        if handle?.isVisible == true && tabFrame().contains(m) { return true }
        let f = topLeft(screen.frame), s = stage
        switch side {
        case .left: return m.x <= f.minX + 1 && m.y >= s.minY && m.y <= s.maxY
        case .right: return m.x >= f.maxX - 2 && m.y >= s.minY && m.y <= s.maxY
        case .top, .bottom: return false             // the menu bar and the Dock are there: the tab only
        }
    }

    func followDrawer(_ now: Date) {
        let m = mouse, down = mouseDown
        if !shown {
            if touching(m) && !down {
                if hotSince == nil { hotSince = now }
                if now.timeIntervalSince(hotSince!) > 0.12 { reveal() }
            } else { hotSince = nil }
            showHandle()
            return
        }
        if animating { return }
        let l = list
        if abs(l.minX - home.minX) > 1 || abs(l.minY - home.minY) > 1 || abs(l.width - home.width) > 1 || abs(l.height - home.height) > 1 {
            if abs(l.width - home.width) > 1 || abs(l.height - home.height) > 1 {                        // resized by its edge
                if !down { thickness = upright ? l.width : l.height; pinned ? makeRoom() : (); reveal() }
                return
            }
            dragging = true
            let old = side
            side = nearestSide(m)
            if down {
                showOutline(cocoa(drawerFrame()))
                side = old
            } else {                                        // let go: snap
                dragging = false
                hideOutline()
                UserDefaults.standard.set(side.rawValue, forKey: "side")
                if pinned { makeRoom() }
                reveal()
                armed = true
            }
            return
        }
        if dragging && !down { dragging = false; hideOutline() }
        if pinned { return }
        let inside = l.insetBy(dx: -14, dy: -14).contains(m)
        if inside { armed = true; awaySince = nil; return }
        if down { conceal(); return }                       // a click somewhere else
        if armed {
            if awaySince == nil { awaySince = now }
            if now.timeIntervalSince(awaySince!) > 0.45 { conceal() }
        }
    }

    /// The tab that sticks out where the hidden drawer is, in every app.
    func tabFrame() -> CGRect {
        let long: CGFloat = 62, deep: CGFloat = 22
        let s = stage
        switch side {
        case .left: return CGRect(x: s.minX, y: (s.midY - long / 2).rounded(), width: deep, height: long)
        case .right: return CGRect(x: s.maxX - deep, y: (s.midY - long / 2).rounded(), width: deep, height: long)
        case .top: return CGRect(x: (s.midX - long / 2).rounded(), y: s.minY, width: long, height: deep)
        case .bottom: return CGRect(x: (s.midX - long / 2).rounded(), y: s.maxY - deep, width: long, height: deep)
        }
    }
    func showHandle() {
        guard slot.width > 0, !animating else { handle?.orderOut(nil); return }
        if handle == nil {
            handle = panel(.clear, border: 0, radius: 0)
            handle!.hasShadow = true
            handle!.collectionBehavior = [.canJoinAllSpaces, .stationary]
            handle!.contentView = TabView()
        }
        let r = cocoa(tabFrame()), v = handle!.contentView as! TabView
        if handle!.frame != r || v.side != side {
            v.side = side
            handle!.setFrame(r, display: true)
            v.needsDisplay = true
            handle!.invalidateShadow()
        }
        if !handle!.isVisible { handle!.orderFrontRegardless() }
    }

    func panel(_ fill: NSColor, border: CGFloat, radius: CGFloat) -> NSWindow {
        let w = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.ignoresMouseEvents = true
        w.level = .floating
        w.isReleasedWhenClosed = false
        w.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        let v = NSView()
        v.wantsLayer = true
        v.layer?.backgroundColor = fill.cgColor
        v.layer?.borderColor = NSColor.controlAccentColor.cgColor
        v.layer?.borderWidth = border
        v.layer?.cornerRadius = radius
        w.contentView = v
        return w
    }
    var outline: NSWindow?                 // where the dragged drawer would snap
    func hideOutline() { outline?.orderOut(nil) }
    func showOutline(_ r: NSRect) {
        if outline == nil { outline = panel(NSColor.controlAccentColor.withAlphaComponent(0.22), border: 3, radius: 10) }
        outline!.setFrame(r, display: true)
        outline!.orderFrontRegardless()
    }

    // ------------------------------------------------------------ the terminals
    func follow() {
        let now = Date()
        tick += 1
        followDrawer(now)
        // looking at the windows costs a little: every time only during a drag, else 5 times a second, and not at all in other apps
        if (ours || dirtySince != nil) && (mouseDown || dirtySince != nil || tick % 5 == 0) { followTerminals(now) }
        if let d = dirtySince, now.timeIntervalSince(d) > 0.35, !mouseDown {
            dirtySince = nil
            settle()
        }
    }

    func followTerminals(_ now: Date) {
        if !tiles.isEmpty { followTiles(now); return }
        guard let (id, b) = frontTerminal() else { termID = 0; return }
        if id != termID {                            // another terminal came to the front: it takes the slot
            termID = id
            if own {                                 // or stays where it is
                slot = b
                dirtySince = now
            } else if abs(b.minX - slot.minX) > 2 || abs(b.minY - slot.minY) > 2 || abs(b.width - slot.width) > 24 || abs(b.height - slot.height) > 24 {
                moveTerminals()
                dirtySince = now                     // and the ones behind it follow
            }
            quietUntil = now.addingTimeInterval(0.25)
            seenTerm = b
        } else if now < quietUntil {
            seenTerm = b                             // Terminal rounds to whole characters
        } else if b != seenTerm || (own && b != slot) {      // moved or resized by hand: that is the size from now on
            seenTerm = b
            slot = b
            dirtySince = now
        }
    }

    /// The drag is over: the terminals behind catch up.
    func settle() {
        UserDefaults.standard.set([slot.minX, slot.minY, slot.width, slot.height].map { Double($0) }, forKey: "slot")
        tellStage()
        if own { return }
        let front = tiles.isEmpty ? [termID] : tiles.map { $0.id }
        tell("""
        repeat with k in (get id of every window)
          try
            if {\(front.map(String.init).joined(separator: ", "))} does not contain (k as integer) and not (miniaturized of window id k) then set bounds of window id k to \(braces(slot))
          end try
        end repeat
        """)
        quietUntil = Date().addingTimeInterval(0.25)
    }

    func tellStage() {
        let s = own && tiles.isEmpty ? free : slot
        web.evaluateJavaScript("window.deckStage=[\(Int(s.minX)),\(Int(s.minY)),\(Int(s.maxX)),\(Int(s.maxY))];setOwn(\(own))")
    }

    /// Everything larger or smaller, kept on this screen.
    func scale(_ f: CGFloat) {
        let s = stage, w = min(max(420, slot.width * f), s.width), h = min(max(260, slot.height * f), s.height)
        slot = CGRect(x: min(max(s.minX, slot.minX), s.maxX - w), y: min(max(s.minY, slot.minY), s.maxY - h), width: w, height: h).integral
        slotChanged()
    }
    @objc func larger() { scale(1.15) }
    @objc func smaller() { scale(1 / 1.15) }
    @objc func fill() { slot = stage; pinned ? makeRoom() : slotChanged() }

    func webView(_ w: WKWebView, didFinish n: WKNavigation!) {
        tellStage()
        reveal()                                     // show once where it lives, then hide
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.armed = true }
    }
    func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows: Bool) -> Bool {
        tell("activate")                             // the Dock icon brings the terminals and the list
        reveal()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { NSApp.activate(ignoringOtherApps: true); self.window.makeKey() }
        return true
    }
    func applicationWillTerminate(_ n: Notification) { server?.terminationHandler = nil; server?.terminate() }

    @objc func closeDeck() { conceal() }
    @objc func newTerminal() { web.evaluateJavaScript("newTerm(false)") }
    @objc func newHere() { web.evaluateJavaScript("newTerm(true)") }
    @objc func reload() { port == 0 ? startServer() : load() }
    @objc func togglePin(_ item: NSMenuItem) {
        pinned.toggle()
        UserDefaults.standard.set(pinned, forKey: "pinned")
        item.state = pinned ? .on : .off
        if pinned { makeRoom() }
        tellStage()
        reveal()
    }

    func buildMenu() {
        let bar = NSMenu()
        func add(_ title: String, _ items: [NSMenuItem]) {
            let top = NSMenuItem(), m = NSMenu(title: title)
            items.forEach(m.addItem)
            top.submenu = m
            bar.addItem(top)
        }
        func item(_ t: String, _ a: Selector, _ k: String) -> NSMenuItem { NSMenuItem(title: t, action: a, keyEquivalent: k) }
        let shift = item("New Terminal in Same Folder", #selector(newHere), "n")
        shift.keyEquivalentModifierMask = [.command, .shift]
        add("Terminal Deck", [item("Hide", #selector(NSApplication.hide(_:)), "h"), item("Quit", #selector(NSApplication.terminate(_:)), "q")])
        add("Terminal", [item("New Terminal", #selector(newTerminal), "n"), shift])
        let pin = item("Always Show", #selector(togglePin(_:)), "t")
        ownItem.state = UserDefaults.standard.bool(forKey: "ownSize") ? .on : .off
        pin.state = UserDefaults.standard.bool(forKey: "pinned") ? .on : .off
        add("Window", [item("Larger", #selector(larger), "+"), item("Smaller", #selector(smaller), "-"), item("Fill Screen", #selector(fill), "0"),
                       ownItem, pin, item("Reload", #selector(reload), "r"),
                       item("Close", #selector(closeDeck), "w")])
        NSApp.mainMenu = bar
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
