<img src="icon/icon-1024.png" alt="" width="96">

# PadMouse

Use a game controller as a mouse on your Mac. Move the pointer with the left stick and scroll with the right. Hold Share to see a live map of the buttons, then release it to get back to what you were doing.

PadMouse lives in the menu bar. It uses Apple’s Game Controller framework and has no third-party dependencies.

## Install

[Download PadMouse for macOS](https://github.com/simonbromander/padmouse/releases/latest/download/PadMouse.zip) · [Interactive controller guide](https://padmouse.brm.dev/)

Requires macOS 13 Ventura or later. The signed, notarized app runs on Apple silicon and Intel Macs.

1. Unzip the download, move PadMouse to Applications and open it. Look for its icon in the menu bar.
2. Allow PadMouse in **System Settings → Privacy & Security → Accessibility**. PadMouse needs this permission to send mouse and keyboard events to other apps. Controller input is processed locally, including while another app is active.
3. Connect a controller that macOS recognizes as an extended gamepad. PadMouse uses the first one it finds.
4. Choose **Show cheat sheet** from the menu bar. Press a button to see its action. While the guide is open, PadMouse pauses mouse and keyboard output.

To open PadMouse automatically, choose **Start at login** in the menu bar. It is off by default. Pause mouse control before playing a game.

## Controls

| Control | Action |
| --- | --- |
| Left stick / right stick | Move the pointer / scroll |
| A / B | Click or hold to drag / right-click |
| L2 / R2 | Double speed / quarter speed |
| X / Y | Escape / Backspace |
| D-pad left / right | Browser back / forward on supported keyboard layouts |
| D-pad down or left stick click | Return |
| Right stick click | Command + Return |
| D-pad up | Hold left Control, useful for [Mumla](https://mumla.app) push-to-talk |
| L1 / R1 | Switch desktops with Control + Left / Right |
| Menu | Mission Control |
| Options | Pause or resume |
| Share | Hold to peek, tap to keep the guide open. Tap again or press B to close. |

Names and available buttons vary by controller. If Share is missing, use the menu bar to open the guide. The menu preview closes automatically after 30 seconds.

## Build from source

Use Xcode 26 with the macOS 26 SDK. A local build targets the current processor.

```sh
git clone https://github.com/simonbromander/padmouse.git
cd padmouse
./build.sh
swiftc -D TESTING *.swift Tests/Disconnect.swift -o build/tests
build/tests
```

Move `build/PadMouse.app` to Applications before granting access. The disconnect test captures events in memory without sending them to macOS.


The build script signs locally with an Apple Development identity when available, falling back to ad hoc signing. After a rebuild you may need to grant Accessibility access again. Run `./icon/generate.sh` to regenerate the macOS icon from the square artwork.

## License

[MIT](LICENSE) © 2026 Simon Bromander.
