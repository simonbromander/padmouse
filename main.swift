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

    // Tuning
    let tickHz = 120.0
    let deadzone: Float = 0.12
    let maxSpeed: CGFloat = 22      // px per tick at full tilt
    let maxScroll: CGFloat = 28     // px per tick at full tilt

    /// Actions run only when mouse control is on, access is granted and the cheat sheet is closed.
    var active: Bool { enabled && !overlay.isVisible && AXIsProcessTrusted() }

    func applicationDidFinishLaunching(_ n: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        // Start at login by default, unless the user turned it off in the menu.
        let login = SMAppService.mainApp
        if !UserDefaults.standard.bool(forKey: "loginItemOptOut") && login.status != .enabled {
            do { try login.register() } catch { NSLog("PadMouse: login item register failed: \(error)") }
        }
        NSLog("PadMouse: login item status \(login.status.rawValue)")
        rebuildMenu()

        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)

        GCController.shouldMonitorBackgroundEvents = true
        NotificationCenter.default.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] _ in self?.attach() }
        NotificationCenter.default.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] _ in self?.attach() }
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
        if service.status == .enabled {
            try? service.unregister()
            UserDefaults.standard.set(true, forKey: "loginItemOptOut")
        } else {
            try? service.register()
            UserDefaults.standard.set(false, forKey: "loginItemOptOut")
            if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        }
        rebuildMenu()
    }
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

    func attach() {
        pad = GCController.controllers().compactMap { $0.extendedGamepad }.first
        rebuildMenu()
        guard let g = pad else { return }
        overlay.model.symbols = PadBinding.symbols(from: g.controller?.physicalInputProfile)

        g.buttonA.pressedChangedHandler = { [weak self] _, _, p in self?.mouseButton(.left, down: p) }
        g.buttonB.pressedChangedHandler = { [weak self] _, _, p in
            guard let s = self else { return }
            if p && s.overlay.isVisible && s.sheetPinned { s.showCheatSheet(false); return }  // B closes a pinned sheet
            s.mouseButton(.right, down: p)
        }
        g.buttonX.pressedChangedHandler = { [weak self] _, _, p in if p { self?.key(53) } }                  // Escape
        g.buttonY.pressedChangedHandler = { [weak self] _, _, p in if p { self?.key(51) } }                  // Backspace
        g.dpad.up.pressedChangedHandler = { [weak self] _, _, p in self?.dictate(p) }                        // Hold Control for Mumla
        g.dpad.down.pressedChangedHandler = { [weak self] _, _, p in if p { self?.key(36) } }               // Return
        // D-pad left and right: back and forward (Cmd+[ / Cmd+]).
        g.dpad.left.pressedChangedHandler = { [weak self] _, _, p in if p { self?.key(33, flags: .maskCommand) } }
        g.dpad.right.pressedChangedHandler = { [weak self] _, _, p in if p { self?.key(30, flags: .maskCommand) } }
        // L1 and R1 switch desktops (Control+Left / Control+Right, the macOS default shortcuts).
        g.leftShoulder.pressedChangedHandler = { [weak self] _, _, p in if p { self?.key(123, flags: .maskControl) } }
        g.rightShoulder.pressedChangedHandler = { [weak self] _, _, p in if p { self?.key(124, flags: .maskControl) } }
        // Left stick click (L3) sends Return. Right stick click (R3) sends Cmd+Return, the "approve" shortcut in Claude.
        g.leftThumbstickButton?.pressedChangedHandler = { [weak self] _, _, p in if p { self?.key(36) } }
        g.rightThumbstickButton?.pressedChangedHandler = { [weak self] _, _, p in if p { self?.key(36, flags: .maskCommand) } }
        g.buttonMenu.pressedChangedHandler = { [weak self] _, _, p in if p { self?.missionControl() } }     // Mission Control
        g.buttonOptions?.pressedChangedHandler = { [weak self] _, _, p in
            guard p, let s = self, !s.overlay.isVisible else { return }
            s.toggle()
        }
        g.controller?.physicalInputProfile.buttons[GCInputButtonShare]?.pressedChangedHandler = { [weak self] _, _, p in
            self?.shareChanged(p)
        }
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
                e.post(tap: .cghidEventTap)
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
                e.post(tap: .cghidEventTap)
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
        guard active || isRelease else { return }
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
        e.post(tap: .cghidEventTap)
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
            e.post(tap: .cghidEventTap)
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
        e.post(tap: .cghidEventTap)
        controlHeld = down
    }

    func releaseAll() {
        if leftDown { mouseButton(.left, down: false) }
        if rightDown { mouseButton(.right, down: false) }
        if controlHeld { dictate(false) }
        leftDown = false; rightDown = false
    }
}

let app = NSApplication.shared
let delegate = PadMouse()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
