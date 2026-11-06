// Draws the PadMouse app icon at 1024 px. Run: swiftc icon/make-icon.swift -o /tmp/mi && /tmp/mi icon/icon-1024.png
import AppKit
import SwiftUI

struct IconView: View {
    var body: some View {
        ZStack {
            // macOS icon grid: 824 px rounded square on a 1024 px canvas.
            RoundedRectangle(cornerRadius: 185, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.42, green: 0.36, blue: 1.0),
                                              Color(red: 0.16, green: 0.10, blue: 0.45)],
                                     startPoint: .top, endPoint: .bottom))
                .overlay(
                    // Soft glass highlight on the top half.
                    RoundedRectangle(cornerRadius: 185, style: .continuous)
                        .fill(LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0.0)],
                                             startPoint: .top, endPoint: .center))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 185, style: .continuous)
                        .strokeBorder(.white.opacity(0.18), lineWidth: 4)
                )
                .frame(width: 824, height: 824)
                .shadow(color: .black.opacity(0.35), radius: 20, y: 12)

            Image(systemName: "gamecontroller.fill")
                .resizable().aspectRatio(contentMode: .fit)
                .frame(width: 560)
                .foregroundStyle(LinearGradient(colors: [.white, Color(white: 0.86)], startPoint: .top, endPoint: .bottom))
                .shadow(color: .black.opacity(0.30), radius: 16, y: 10)
                .offset(y: 40)

            Image(systemName: "cursorarrow")
                .resizable().aspectRatio(contentMode: .fit)
                .frame(height: 250)
                .foregroundStyle(LinearGradient(colors: [Color(red: 1.0, green: 0.78, blue: 0.25),
                                                         Color(red: 1.0, green: 0.52, blue: 0.18)],
                                                startPoint: .top, endPoint: .bottom))
                .shadow(color: .black.opacity(0.40), radius: 14, y: 8)
                .offset(x: 170, y: -170)
        }
        .frame(width: 1024, height: 1024)
    }
}

@MainActor func render() {
    let r = ImageRenderer(content: IconView())
    r.scale = 1
    guard let img = r.nsImage, let tiff = img.tiffRepresentation,
          let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { fatalError("render failed") }
    try! png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
}
MainActor.assumeIsolated { render() }
