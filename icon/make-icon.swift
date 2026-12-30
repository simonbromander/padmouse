// Run from the repository root with ./icon/generate.sh
import AppKit
import SwiftUI

@MainActor func render() throws {
    guard let artwork = NSImage(contentsOfFile: "icon/artwork.png") else {
        fatalError("Missing icon/artwork.png")
    }
    let mask = RoundedRectangle(cornerRadius: 185, style: .continuous)
    let view = Image(nsImage: artwork)
        .resizable().interpolation(.high)
        .frame(width: 824, height: 824)
        .clipShape(mask)
        .overlay(mask.strokeBorder(LinearGradient(colors: [.white.opacity(0.25), .white.opacity(0.045)], startPoint: .top, endPoint: .bottom), lineWidth: 3))
        .shadow(color: .black.opacity(0.24), radius: 16, y: 12)
        .frame(width: 1024, height: 1024)
    let renderer = ImageRenderer(content: view)
    renderer.scale = 1
    guard let image = renderer.cgImage,
          let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    else { fatalError("Could not render icon") }
    try png.write(to: URL(fileURLWithPath: "icon/icon-1024.png"))
}

try MainActor.assumeIsolated { try render() }
