import AppKit

// swiftc -D TESTING *.swift Tests/Disconnect.swift -o build/tests && build/tests
func runTests() {
    let app = PadMouse()
    var events: [CGEventType] = []
    app.postEvent = { event in
        events.append(event.type)
        if event.type == .flagsChanged {
            precondition(!event.flags.contains(.maskControl))
            precondition(event.getIntegerValueField(.keyboardEventKeycode) == 59)
        }
    }
    app.enabled = false
    app.leftDown = true
    app.rightDown = true
    app.controlHeld = true
    app.ignoreShareRelease = true
    app.sheetPinned = true
    app.scrollRemainder.x = 0.6
    app.overlay.model.pressed = ["A"]
    app.resetController()
    precondition(events == [.leftMouseUp, .rightMouseUp, .flagsChanged])
    precondition(!app.leftDown && !app.rightDown && !app.controlHeld)
    precondition(!app.sheetPinned && !app.ignoreShareRelease && app.overlay.model.pressed.isEmpty)
    precondition(app.scrollRemainder == .zero)
    app.resetController()
    precondition(events.count == 3)
    print("Disconnect releases and state reset passed")
}
