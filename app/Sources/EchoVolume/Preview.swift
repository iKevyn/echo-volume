import SwiftUI
import AppKit

// ECHO_PREVIEW=/caminho/saida → renderiza as telas com dados de exemplo em PNG e sai
@MainActor
enum PreviewRender {
    static func run(_ dir: String) {
        let s = Store()
        s.devices = [
            Device(serial: "a", name: "Echo Dot Sala", family: "ECHO", type: nil, online: true, group: false, volume: 30, muted: false),
            // Device(serial: "b", name: "Echo Studio Quarto", family: "ECHO", type: nil, online: true, group: false, volume: 30, muted: false),
            // Device(serial: "c", name: "Echo Show Cozinha", family: "KNIGHT", type: nil, online: true, group: false, volume: 70, muted: false),
            // Device(serial: "d", name: "Echo Dot Escritório", family: "ECHO", type: nil, online: false, group: false, volume: 40, muted: false),
            // Device(serial: "e", name: "Casa toda", family: "WHA", type: nil, online: true, group: true, volume: 50, muted: false),
        ]
        s.selected = "a"
        s.phase = .ready
        s.btLoaded = true
        save(RootView(store: s, openLogin: { _ in }), "\(dir)/ready.png")
        let l = Store(); l.phase = .login(URL(string: "http://x")!)
        save(RootView(store: l, openLogin: { _ in }), "\(dir)/login.png")
        save(HUDView(name: "Echo Dot Sala", level: 6, colors: Palette.pairs[0]), "\(dir)/hud.png")
        let icon = AppDelegate.ringImage(level: 3, dim: false)
        icon.size = NSSize(width: 72, height: 72)
        if let t = icon.tiffRepresentation { try? NSBitmapImageRep(data: t)?.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/menubar.png")) }
        let blue = AppDelegate.ringImage(level: 3, dim: false, echoOut: true)
        blue.size = NSSize(width: 72, height: 72)
        if let t = blue.tiffRepresentation { try? NSBitmapImageRep(data: t)?.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/menubar-echo.png")) }
    }
    static func save<V: View>(_ v: V, _ path: String) {
        let r = ImageRenderer(content: v.background(Color(nsColor: .windowBackgroundColor)).environment(\.colorScheme, .light))
        r.scale = 2
        if let img = r.nsImage, let t = img.tiffRepresentation, let b = NSBitmapImageRep(data: t),
           let png = b.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: path))
        }
    }
}
