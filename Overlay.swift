// Cheat sheet overlay: a glass panel that lists every control while the Share button is held.
import AppKit
import SwiftUI
import GameController

struct PadBinding: Identifiable {
    let id: String          // GameController element name, e.g. GCInputButtonA
    let fallbackSymbol: String
    let label: String
    var hint: String? = nil
    /// Elements that light up this row. Defaults to `id`.
    var pressIds: [String]? = nil

    static let dpadUp = "Direction Pad Up", dpadDown = "Direction Pad Down"
    static let dpadLeft = "Direction Pad Left", dpadRight = "Direction Pad Right"

    static let groups: [(title: String, items: [PadBinding])] = [
        ("Mouse", [
            PadBinding(id: GCInputLeftThumbstick, fallbackSymbol: "l.joystick.fill", label: "Move pointer"),
            PadBinding(id: GCInputRightThumbstick, fallbackSymbol: "r.joystick.fill", label: "Scroll"),
            PadBinding(id: GCInputButtonA, fallbackSymbol: "a.circle.fill", label: "Left click", hint: "Hold to drag"),
            PadBinding(id: GCInputButtonB, fallbackSymbol: "b.circle.fill", label: "Right click"),
            PadBinding(id: GCInputRightTrigger, fallbackSymbol: "r2.rectangle.roundedtop.fill", label: "Precise pointer", hint: "Hold"),
            PadBinding(id: GCInputLeftTrigger, fallbackSymbol: "l2.rectangle.roundedtop.fill", label: "Fast pointer", hint: "Hold"),
        ]),
        ("Keys", [
            PadBinding(id: GCInputButtonX, fallbackSymbol: "x.circle.fill", label: "Escape"),
            PadBinding(id: GCInputButtonY, fallbackSymbol: "y.circle.fill", label: "Backspace"),
            PadBinding(id: GCInputDirectionPad, fallbackSymbol: "dpad.fill", label: "Back and forward", hint: "D-pad ← → · ⌘[ ⌘]", pressIds: [dpadLeft, dpadRight]),
            PadBinding(id: dpadDown, fallbackSymbol: "dpad.down.filled", label: "Return", hint: "Or press the left stick (L3)", pressIds: [dpadDown, GCInputLeftThumbstickButton]),
            PadBinding(id: GCInputRightThumbstickButton, fallbackSymbol: "r.joystick.press.down.fill", label: "Approve (⌘ Return)", hint: "Press the right stick (R3)"),
            PadBinding(id: GCInputButtonMenu, fallbackSymbol: "line.3.horizontal.circle.fill", label: "Mission Control"),
            PadBinding(id: GCInputLeftShoulder, fallbackSymbol: "l1.rectangle.roundedbottom.fill", label: "Desktop to the left"),
            PadBinding(id: GCInputRightShoulder, fallbackSymbol: "r1.rectangle.roundedbottom.fill", label: "Desktop to the right"),
        ]),
        ("Voice and app", [
            PadBinding(id: dpadUp, fallbackSymbol: "dpad.up.filled", label: "Dictate with Mumla", hint: "Hold and talk"),
            PadBinding(id: GCInputButtonOptions, fallbackSymbol: "ellipsis.circle.fill", label: "Pause or resume"),
            PadBinding(id: GCInputButtonShare, fallbackSymbol: "square.and.arrow.up.circle.fill", label: "Show this cheat sheet", hint: "Tap to keep open · hold to peek"),
        ]),
    ]

    static var all: [PadBinding] { groups.flatMap { $0.items } }

    /// SF Symbol names that the controller itself reports, so the glyphs match the real buttons.
    static func symbols(from profile: GCPhysicalInputProfile?) -> [String: String] {
        var out: [String: String] = [:]
        for b in all {
            if let name = profile?.elements[b.id]?.sfSymbolsName, NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil {
                out[b.id] = name
            }
        }
        return out
    }

    /// Element names that are pressed or tilted right now.
    static func pressed(in profile: GCPhysicalInputProfile?) -> Set<String> {
        guard let profile else { return [] }
        var out = Set<String>()
        for b in all {
            for id in b.pressIds ?? [b.id] {
                if let btn = profile.buttons[id], btn.isPressed { out.insert(b.id) }
                if let pad = profile.dpads[id], hypotf(pad.xAxis.value, pad.yAxis.value) > 0.3 { out.insert(b.id) }
            }
        }
        return out
    }
}

final class OverlayModel: ObservableObject {
    @Published var pressed: Set<String> = []
    @Published var symbols: [String: String] = [:]
    @Published var controllerName = ""
    @Published var paused = false
    @Published var pinned = false

    func update(pressed new: Set<String>) {
        if new != pressed { pressed = new }
    }
}

struct CheatSheetView: View {
    @ObservedObject var model: OverlayModel

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 10) {
                Image(systemName: "gamecontroller.fill").font(.title2)
                Text("PadMouse").font(.title2.weight(.semibold))
                if model.paused {
                    Text("Paused").font(.caption.weight(.semibold))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Color.orange.opacity(0.35), in: Capsule())
                }
                Spacer()
                Text(model.controllerName).font(.callout).foregroundStyle(.secondary)
            }
            HStack(alignment: .top, spacing: 24) {
                ForEach(PadBinding.groups, id: \.title) { group in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(group.title.uppercased())
                            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            .padding(.leading, 8).padding(.bottom, 4)
                        ForEach(group.items) { row($0) }
                    }
                    .frame(width: 236, alignment: .leading)
                }
            }
            Text(model.pinned ? "Press a button to find it. Press Share or B to close." : "Press a button to find it. Release Share to close, or tap Share to keep it open.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .padding(28)
        .modifier(GlassBackground())
        .padding(24)  // room for the glass shadow
    }

    func row(_ b: PadBinding) -> some View {
        let on = model.pressed.contains(b.id)
        return HStack(spacing: 12) {
            Image(systemName: model.symbols[b.id] ?? b.fallbackSymbol)
                .font(.system(size: 22, weight: .regular))
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(b.label).font(.body.weight(.medium))
                if let hint = b.hint { Text(hint).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(on ? Color.accentColor.opacity(0.4) : Color.clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .scaleEffect(on ? 1.03 : 1)
        .animation(.easeOut(duration: 0.12), value: on)
    }
}

struct GlassBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.glassEffect(.regular, in: .rect(cornerRadius: 28))
        } else {
            content.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        }
    }
}

final class CheatSheetOverlay {
    let model = OverlayModel()
    private var panel: NSPanel?
    private(set) var isVisible = false

    func setVisible(_ show: Bool) {
        guard show != isVisible else { return }
        isVisible = show
        if show { model.pressed = [] }
        let p = panel ?? makePanel()
        if show {
            position(p)
            p.alphaValue = 0
            p.orderFrontRegardless()
        }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = show ? 0.15 : 0.2
            p.animator().alphaValue = show ? 1 : 0
        }, completionHandler: { [weak self] in
            if self?.isVisible == false { p.orderOut(nil) }
        })
    }

    private func makePanel() -> NSPanel {
        let host = NSHostingView(rootView: CheatSheetView(model: model))
        let p = NSPanel(contentRect: NSRect(origin: .zero, size: host.fittingSize),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.contentView = host
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = .screenSaver
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        panel = p
        return p
    }

    /// Center the panel on the screen that holds the pointer.
    private func position(_ p: NSPanel) {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        guard let f = screen?.visibleFrame else { return }
        let size = p.contentView?.fittingSize ?? p.frame.size
        p.setFrame(NSRect(x: f.midX - size.width / 2, y: f.midY - size.height / 2, width: size.width, height: size.height), display: true)
    }
}
