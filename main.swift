// PadMouse: use a game controller (e.g. Stadia) as mouse and keyboard on macOS.
import AppKit
import GameController
import ApplicationServices
import ServiceManagement

final class PadMouse: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem!
    var enabled = true
    var pad: GCExtendedGamepad?
    var leftDown = false
    var rightDown = false
    var controlHeld = false
    var lastClickTime: TimeInterval = 0
    var lastClickPoint = CGPoint.zero
    var clickCount: Int64 = 0
    var scrollRemainder = CGPoint.zero
    let source = CGEventSource(stateID: .hidSystemState)
    let overlay = CheatSheetOverlay()
    var postEvent: (CGEvent) -> Void = { $0.post(tap: .cghidEventTap) }

    // Tuning
    let tickHz = 120.0
    let deadzone: Float = 0.12
    let maxSpeed: CGFloat = 22      // px per tick at full tilt
    let maxScroll: CGFloat = 28     // px per tick at full tilt

    /// Actions run only when mouse control is on, access is granted and the cheat sheet is closed.
    var active: Bool { enabled && !overlay.isVisible && AXIsProcessTrusted() }

    func applicationDidFinishLaunching(_ n: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        // Only register when explicitly requested from the menu.
        rebuildMenu()

        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)

        GCController.shouldMonitorBackgroundEvents = true
        NotificationCenter.default.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] _ in self?.attach() }
        NotificationCenter.default.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] note in
            self?.attach(excluding: note.object as? GCController)
        }
        GCController.startWirelessControllerDiscovery {}
        attach()

        #if DEBUG
        // Test hook, only in debug builds: trigger an action without the controller.
        DistributedNotificationCenter.default().addObserver(forName: Notification.Name("local.padmouse.test"), object: nil, queue: .main) { [weak self] n in
            switch n.object as? String {
            case "desktopLeft": self?.key(123, flags: .maskControl)
            case "desktopRight": self?.key(124, flags: .maskControl)
            default: break
            }
        }
        #endif
        Timer.scheduledTimer(withTimeInterval: 1.0 / tickHz, repeats: true) { [weak self] _ in self?.tick() }
        Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in self?.rebuildMenu() }
    }

    func rebuildMenu() {
        let trusted = AXIsProcessTrusted()
        // Template symbols are monochrome and follow the menu bar's light or dark look.
        let running = trusted && enabled && pad != nil
        let symbol = !trusted ? "exclamationmark.triangle.fill" : (running ? "gamecontroller.fill" : "gamecontroller")
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "PadMouse")
        image?.isTemplate = true
        statusItem.button?.image = image
        statusItem.button?.title = ""
        statusItem.button?.appearsDisabled = trusted && !running
        let m = NSMenu()
        let name = pad?.controller?.vendorName ?? "No controller"
        m.addItem(withTitle: "Controller: \(name)", action: nil, keyEquivalent: "")
        m.addItem(withTitle: trusted ? "Accessibility: granted" : "Accessibility: NOT granted", action: nil, keyEquivalent: "")
        m.addItem(.separator())
        let s = m.addItem(withTitle: "Show cheat sheet", action: #selector(previewCheatSheet), keyEquivalent: "")
        s.target = self
        let t = m.addItem(withTitle: enabled ? "Pause mouse control" : "Resume mouse control", action: #selector(toggle), keyEquivalent: "")
        t.target = self
        let l = m.addItem(withTitle: "Start at login", action: #selector(toggleLoginItem), keyEquivalent: "")
        l.target = self
        l.state = SMAppService.mainApp.status == .enabled ? .on : .off
        m.addItem(.separator())
        let q = m.addItem(withTitle: "Quit PadMouse", action: #selector(quit), keyEquivalent: "q")
        q.target = self
        statusItem.menu = m
    }

    @objc func toggle() { enabled.toggle(); releaseAll(); rebuildMenu() }
    @objc func toggleLoginItem() {
        let service = SMAppService.mainApp
        do {
            switch service.status {
            case .enabled: try service.unregister()
            case .requiresApproval: SMAppService.openSystemSettingsLoginItems()
            default:
                try service.register()
                if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            }
        } catch {
            NSAlert(error: error).runModal()
        }
        rebuildMenu()
    }
    func applicationWillTerminate(_ notification: Notification) { releaseAll() }
    @objc func quit() { releaseAll(); NSApp.terminate(nil) }
    @objc func previewCheatSheet() {
        // Opened from the menu: stay open until Share or B, or 30 seconds pass.
        showCheatSheet(true, pinned: true)
        let session = sheetSession
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in
            if self?.sheetSession == session { self?.showCheatSheet(false) }
        }
    }

    // Cheat sheet: hold Share to peek (closes on release), tap Share to keep it open.
    var sheetPinned = false
    var sheetSession = 0
    var shareDownAt: TimeInterval = 0
    var ignoreShareRelease = false
    let tapLimit: TimeInterval = 0.4

    func showCheatSheet(_ show: Bool, pinned: Bool = false) {
        if show { releaseAll(); sheetSession += 1 }
        sheetPinned = show && pinned
        overlay.model.pinned = sheetPinned
        overlay.model.controllerName = pad?.controller?.vendorName ?? "No controller"
        overlay.model.paused = !enabled
        overlay.setVisible(show)
    }

    func shareChanged(_ down: Bool) {
        let now = ProcessInfo.processInfo.systemUptime
        if down {
            if overlay.isVisible && sheetPinned {   // second tap closes a pinned sheet
                showCheatSheet(false)
                ignoreShareRelease = true
                return
            }
            shareDownAt = now
            showCheatSheet(true)
        } else {
            if ignoreShareRelease { ignoreShareRelease = false; return }
            guard overlay.isVisible else { return }
            if now - shareDownAt < tapLimit { showCheatSheet(true, pinned: true) }  // short tap: keep open
            else { showCheatSheet(false) }                                          // hold: close on release
        }
    }

    private var boundButtons: [GCControllerButtonInput] = []
    private var generation = 0

    func resetController() {
        // A disconnect can arrive without a final button-up callback.
        generation += 1
        for button in boundButtons { button.pressedChangedHandler = nil }
        boundButtons.removeAll()
        releaseAll()
        pad = nil
        if overlay.isVisible { showCheatSheet(false) }
        sheetSession += 1
        sheetPinned = false
        ignoreShareRelease = false
        shareDownAt = 0
        overlay.model.pressed = []
        overlay.model.symbols = [:]
        scrollRemainder = .zero
        lastClickTime = 0
        clickCount = 0
    }

    func attach(excluding disconnected: GCController? = nil) {
        let next = GCController.controllers().filter { $0 !== disconnected }.compactMap { $0.extendedGamepad }.first
        guard next !== pad else { return }
        resetController()
        pad = next
        rebuildMenu()
        guard let g = next else { return }
        overlay.model.symbols = PadBinding.symbols(from: g.controller?.physicalInputProfile)

        let session = generation
        func bind(_ button: GCControllerButtonInput?, _ action: @escaping (PadMouse, Bool) -> Void) {
            guard let button else { return }
            boundButtons.append(button)
            button.pressedChangedHandler = { [weak self] _, _, pressed in
                // Ignore deliveries queued before a disconnect or controller swap.
                guard let self, self.generation == session else { return }
                action(self, pressed)
            }
        }
        bind(g.buttonA) { $0.mouseButton(.left, down: $1) }
        bind(g.buttonB) { app, pressed in
            if pressed && app.overlay.isVisible && app.sheetPinned {
                app.showCheatSheet(false)
                return
            }
            app.mouseButton(.right, down: pressed)
        }
        bind(g.buttonX) { if $1 { $0.key(53) } } // Escape
        bind(g.buttonY) { if $1 { $0.key(51) } } // Backspace
        bind(g.dpad.up) { $0.dictate($1) }
        bind(g.dpad.down) { if $1 { $0.key(36) } }
        bind(g.dpad.left) { if $1 { $0.key(33, flags: .maskCommand) } }
        bind(g.dpad.right) { if $1 { $0.key(30, flags: .maskCommand) } }
        bind(g.leftShoulder) { if $1 { $0.key(123, flags: .maskControl) } }
        bind(g.rightShoulder) { if $1 { $0.key(124, flags: .maskControl) } }
        bind(g.leftThumbstickButton) { if $1 { $0.key(36) } }
        bind(g.rightThumbstickButton) { if $1 { $0.key(36, flags: .maskCommand) } }
        bind(g.buttonMenu) { if $1 { $0.missionControl() } }
        bind(g.buttonOptions) { if $1 && !$0.overlay.isVisible { $0.toggle() } }
        bind(g.controller?.physicalInputProfile.buttons[GCInputButtonShare]) { $0.shareChanged($1) }
    }

    // MARK: Pointer and scroll

    func curve(_ x: Float, _ y: Float) -> (CGFloat, CGFloat) {
        let m = sqrtf(x * x + y * y)
        guard m > deadzone else { return (0, 0) }
        let n = min(1, (m - deadzone) / (1 - deadzone))
        let k = CGFloat(n * n) / CGFloat(m)   // quadratic response for fine control
        return (CGFloat(x) * k, CGFloat(y) * k)
    }

    func tick() {
        guard let g = pad else { return }
        if overlay.isVisible {
            overlay.model.update(pressed: PadBinding.pressed(in: g.controller?.physicalInputProfile))
            return
        }
        guard active else { return }
        var speed = maxSpeed
        if g.rightTrigger.value > 0.3 { speed *= 0.25 }  // R2: precision
        if g.leftTrigger.value > 0.3 { speed *= 2.0 }    // L2: fast

        let (mx, my) = curve(g.leftThumbstick.xAxis.value, g.leftThumbstick.yAxis.value)
        if mx != 0 || my != 0 {
            var p = CGEvent(source: nil)?.location ?? .zero
            p.x += mx * speed
            p.y -= my * speed
            p = clampToDisplays(p)
            let type: CGEventType = leftDown ? .leftMouseDragged : (rightDown ? .rightMouseDragged : .mouseMoved)
            let btn: CGMouseButton = rightDown && !leftDown ? .right : .left
            if let e = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: p, mouseButton: btn) {
                e.setIntegerValueField(.mouseEventDeltaX, value: Int64(mx * speed))
                e.setIntegerValueField(.mouseEventDeltaY, value: Int64(-my * speed))
                e.flags = []  // Never inherit a held modifier (Control+click would be a right click).
                postEvent(e)
            }
        }

        let (sx, sy) = curve(g.rightThumbstick.xAxis.value, g.rightThumbstick.yAxis.value)
        if sx != 0 || sy != 0 {
            scrollRemainder.x += -sx * maxScroll
            scrollRemainder.y += sy * maxScroll
            let dx = Int32(scrollRemainder.x), dy = Int32(scrollRemainder.y)
            scrollRemainder.x -= CGFloat(dx); scrollRemainder.y -= CGFloat(dy)
            if dx != 0 || dy != 0,
               let e = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2, wheel1: dy, wheel2: dx, wheel3: 0) {
                e.flags = []
                postEvent(e)
            }
        }
    }

    func clampToDisplays(_ p: CGPoint) -> CGPoint {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var n: UInt32 = 0
        CGGetActiveDisplayList(16, &ids, &n)
        let rects = ids.prefix(Int(n)).map { CGDisplayBounds($0) }
        if rects.contains(where: { $0.contains(p) }) { return p }
        // Snap to the nearest point on the nearest display.
        var best = p, bestD = CGFloat.infinity
        for r in rects {
            let q = CGPoint(x: min(max(p.x, r.minX), r.maxX - 1), y: min(max(p.y, r.minY), r.maxY - 1))
            let d = hypot(q.x - p.x, q.y - p.y)
            if d < bestD { bestD = d; best = q }
        }
        return best
    }

    // MARK: Clicks and keys

    func mouseButton(_ b: CGMouseButton, down: Bool) {
        // Always deliver a release for a press we sent, even if control was paused meanwhile.
        let isRelease = !down && ((b == .left && leftDown) || (b == .right && rightDown))
        guard down ? active : isRelease else { return }
        let p = CGEvent(source: nil)?.location ?? .zero
        let type: CGEventType
        switch (b, down) {
        case (.left, true): type = .leftMouseDown; leftDown = true
        case (.left, false): type = .leftMouseUp; leftDown = false
        case (.right, true): type = .rightMouseDown; rightDown = true
        default: type = .rightMouseUp; rightDown = false
        }
        if b == .left && down {
            let now = ProcessInfo.processInfo.systemUptime
            let near = hypot(p.x - lastClickPoint.x, p.y - lastClickPoint.y) < 6
            clickCount = (now - lastClickTime < NSEvent.doubleClickInterval && near) ? clickCount + 1 : 1
            lastClickTime = now; lastClickPoint = p
        }
        guard let e = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: p, mouseButton: b) else { return }
        e.setIntegerValueField(.mouseEventClickState, value: b == .left ? clickCount : 1)
        e.flags = []  // Never inherit a held modifier (Control+click would be a right click).
        postEvent(e)
    }

    /// Send one key press. Modifier keys in `flags` are pressed and released as separate events,
    /// like a real keyboard does. macOS system shortcuts (such as Control+Arrow to switch desktops)
    /// ignore a key event that only carries modifier flags.
    func key(_ code: CGKeyCode, flags: CGEventFlags = []) {
        guard active else { return }
        let modifierKeys: [(CGEventFlags, CGKeyCode)] = [(.maskControl, 59), (.maskAlternate, 58), (.maskShift, 56), (.maskCommand, 55)]
        let mods = modifierKeys.filter { flags.contains($0.0) }
        var extra: CGEventFlags = []
        // A real keyboard marks arrow keys with these flags. Some apps and system shortcuts need them.
        if (123...126).contains(code) { extra = [.maskNumericPad, .maskSecondaryFn] }

        var held: CGEventFlags = []
        func post(_ k: CGKeyCode, down: Bool, flags f: CGEventFlags, modifier: Bool) {
            guard let e = CGEvent(keyboardEventSource: source, virtualKey: k, keyDown: down) else { return }
            if modifier { e.type = .flagsChanged }
            e.flags = f
            postEvent(e)
        }
        for (flag, k) in mods { held.insert(flag); post(k, down: true, flags: held, modifier: true) }
        post(code, down: true, flags: held.union(extra), modifier: false)
        post(code, down: false, flags: held.union(extra), modifier: false)
        for (flag, k) in mods.reversed() { held.remove(flag); post(k, down: false, flags: held, modifier: true) }
    }

    /// Open Mission Control directly, so it works whatever the keyboard shortcut is.
    func missionControl() {
        guard active else { return }
        let url = URL(fileURLWithPath: "/System/Applications/Mission Control.app")
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: cfg)
    }

    /// Hold or release the left Control key. Mumla starts dictation while Control is held.
    func dictate(_ down: Bool) {
        if down { guard active, !controlHeld else { return } } else { guard controlHeld else { return } }
        guard let e = CGEvent(keyboardEventSource: source, virtualKey: 59, keyDown: down) else { return }
        e.type = .flagsChanged
        // 0x1 is the device bit for the left Control key (NX_DEVICELCTLKEYMASK).
        e.flags = down ? CGEventFlags(rawValue: CGEventFlags.maskControl.rawValue | 0x1) : []
        postEvent(e)
        controlHeld = down
    }

    func releaseAll() {
        if leftDown { mouseButton(.left, down: false) }
        if rightDown { mouseButton(.right, down: false) }
        if controlHeld { dictate(false) }
        leftDown = false; rightDown = false; controlHeld = false
    }
}

#if TESTING
runTests()
#else
let app = NSApplication.shared
let delegate = PadMouse()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
#endif
