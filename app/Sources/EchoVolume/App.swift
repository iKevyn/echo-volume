import AppKit
import SwiftUI
import Combine
import Carbon

@main
struct Main {
    static func main() {
        if let dir = ProcessInfo.processInfo.environment["ECHO_PREVIEW"] {
            MainActor.assumeIsolated { PreviewRender.run(dir) }
            return
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = Store()
    var item: NSStatusItem!
    let popover = NSPopover()
    var server: Process?
    var quitting = false
    var timer: Timer?
    var ticks = 0
    var hotkeys: HotKeys?
    var bag = Set<AnyCancellable>()
    let hud = HUD()
    var scrollAcc: CGFloat = 0
    var echoOut = false

    func applicationDidFinishLaunching(_ n: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(statusClicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        item.button?.imagePosition = .imageLeading
        // some da menu bar enquanto o Mochi está aberto (ele mostra isto na ilha)
        item.isVisible = MochiAware.shared.showIcon
        MochiAware.shared.onChange = { [weak self] show in
            guard let self, !self.popover.isShown else { return }
            self.item.isVisible = show
        }
        NotificationCenter.default.addObserver(forName: NSPopover.didCloseNotification, object: popover, queue: .main) { [weak self] _ in
            self?.item.isVisible = MochiAware.shared.showIcon
        }
        // card da Alexa na ilha do Mochi pede o popover de opções
        DistributedNotificationCenter.default().addObserver(forName: .init("dev.kevyn.echovolume.open"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.popover.isShown else { return }
                self.togglePopover()
            }
        }
        // ilha do Mochi: "Som do Mac no Echo" (conecta + troca a saída do Mac aqui)
        DistributedNotificationCenter.default().addObserver(forName: .init("dev.kevyn.echovolume.bluetooth"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                Task { await self.store.loadBluetooth(); self.store.toggleBluetooth() }
            }
        }
        item.button?.toolTip = "Echo Volume · rola a rodinha aqui pra mudar o volume"

        let host = NSHostingController(rootView: RootView(store: store, openLogin: { url in
            let safari = URL(fileURLWithPath: "/Applications/Safari.app")
            NSWorkspace.shared.open([url], withApplicationAt: safari, configuration: NSWorkspace.OpenConfiguration())
        }))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        popover.behavior = .transient
        popover.animates = true

        store.$devices.combineLatest(store.$selected, store.$phase)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateIcon() }
            .store(in: &bag)

        store.onLevelChange = { [weak self] d in
            guard let self else { return }
            self.updateIcon()
            if !self.popover.isShown {
                self.hud.show(name: d.name, level: self.store.level(d),
                              colors: Palette.pair(for: d, in: self.store.devices))
            }
        }

        NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] e in
            guard let self, let w = self.item.button?.window, e.window === w else { return e }
            self.handleScroll(e)
            return nil
        }

        hotkeys = HotKeys { [weak self] key in
            guard let self, self.store.phase == .ready else { return }
            switch key {
            case .up: self.store.bump(1)
            case .down: self.store.bump(-1)
            case .mute: self.store.toggleMute()
            }
        }

        AudioOut.onDefaultOutputChange { [weak self] in
            MainActor.assumeIsolated { self?.checkEchoOutput() }
        }
        echoOut = AudioOut.outputIsEcho(deviceName: store.current?.name)

        startServerIfNeeded()
        Task { await store.refreshStatus() }
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        updateIcon()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !popover.isShown { togglePopover() }
        return false
    }

    func applicationWillTerminate(_ n: Notification) {
        quitting = true
        server?.terminate()
    }

    func checkEchoOutput() {
        let now = AudioOut.outputIsEcho(deviceName: store.current?.name)
        if now != echoOut { echoOut = now; updateIcon() }
    }

    func tick() {
        ticks += 1
        checkEchoOutput()
        if store.phase != .ready || ticks % 15 == 0 || (popover.isShown && ticks % 3 == 0) {
            Task { await store.refreshStatus() }
        }
    }

    /// Clique direito (ou ⌃clique) no ícone = menu com Sair; clique normal = popover.
    @objc func statusClicked() {
        let e = NSApp.currentEvent
        guard e?.type == .rightMouseUp || e?.modifierFlags.contains(.control) == true else {
            togglePopover(); return
        }
        if popover.isShown { popover.performClose(nil) }
        let menu = NSMenu()
        let quit = NSMenuItem(title: "Sair do Echo Volume", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        menu.addItem(quit)
        item.menu = menu
        item.button?.performClick(nil)
        item.menu = nil
    }

    @objc func togglePopover() {
        // escondido por causa do Mochi: aparece só enquanto o popover está aberto
        if !item.isVisible {
            item.isVisible = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in self?.togglePopover() }
            return
        }
        guard let b = item.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            Task { await store.refreshStatus(); await store.loadBluetooth() }
            popover.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    func handleScroll(_ e: NSEvent) {
        guard store.phase == .ready else { return }
        var dy = e.scrollingDeltaY
        if e.isDirectionInvertedFromDevice { dy = -dy }
        scrollAcc += dy
        let step: CGFloat = e.hasPreciseScrollingDeltas ? 14 : 0.9
        while abs(scrollAcc) >= step {
            store.bump(scrollAcc > 0 ? -1 : 1)
            scrollAcc += scrollAcc > 0 ? -step : step
        }
    }

    func updateIcon() {
        guard let b = item?.button else { return }
        var lvl: Int? = nil
        if store.phase == .ready, let d = store.current { lvl = store.level(d) }
        b.image = Self.ringImage(level: lvl ?? 0, dim: lvl == nil, echoOut: echoOut)
        b.title = ""
        b.imagePosition = .imageOnly
        let tip = lvl.map { "Echo Volume · volume \($0)/10 · rola a rodinha aqui pra mudar" } ?? "Echo Volume"
        b.toolTip = echoOut ? tip + " · som do Mac saindo no Echo" : tip
    }

    static let alexaBlue = NSColor(srgbRed: 0, green: 0.79, blue: 1, alpha: 1)

    // Echo Dot em vetor: bolinha + anel de luz embaixo. Normal = template (segue o tema da barra);
    // com o som do Mac saindo no Echo o anel acende azul Alexa, igual a original.
    static func ringImage(level: Int, dim: Bool, echoOut: Bool = false) -> NSImage {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            // ~15 pt de altura, igual aos outros ícones da barra (era 7.4 e ficava menor)
            let c = NSPoint(x: 9, y: 9.0)
            let r: CGFloat = 7.9
            let flatY = c.y - r * 0.88
            let sphere = NSBezierPath(ovalIn: NSRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
            let alpha: CGFloat = dim ? 0.5 : 1
            // labelColor resolve na hora de desenhar (preto na barra clara, branco na escura)
            let ink: NSColor = echoOut ? .labelColor : .black
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(rect: NSRect(x: 0, y: flatY, width: 18, height: 18)).addClip()
            // corpo de tecido (meio transparente) + contorno
            ink.withAlphaComponent(0.35 * alpha).setFill()
            sphere.fill()
            sphere.addClip()
            // anel de luz (sólido)
            (echoOut ? alexaBlue : ink.withAlphaComponent(alpha)).setFill()
            NSBezierPath(rect: NSRect(x: 0, y: flatY, width: 18, height: r * 0.27)).fill()
            ink.withAlphaComponent(alpha).setStroke(); sphere.lineWidth = 2.4; sphere.stroke()
            if echoOut {
                // anel por cima do contorno, pra luz azul ficar inteira
                alexaBlue.setFill()
                NSBezierPath(rect: NSRect(x: 0, y: flatY, width: 18, height: r * 0.27)).fill()
            }
            NSGraphicsContext.restoreGraphicsState()
            return true
        }
        img.isTemplate = !echoOut
        return img
    }

    // MARK: servidor Node

    func startServerIfNeeded() {
        Task {
            if await serverAlive() { return }
            launchServer()
        }
    }

    func serverAlive() async -> Bool {
        var req = URLRequest(url: URL(string: "http://127.0.0.1:37641/status")!)
        req.timeoutInterval = 1.5
        return (try? await URLSession.shared.data(for: req)) != nil
    }

    func launchServer() {
        guard let script = Bundle.main.resourceURL?.appendingPathComponent("server/server.js"),
              FileManager.default.fileExists(atPath: script.path) else {
            store.phase = .error("Não achei o motorzinho do app (server.js). Reinstala o Echo Volume.")
            return
        }
        let candidates = ["/opt/homebrew/bin/node", "/usr/local/bin/node", "/usr/bin/node"]
        guard let node = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            store.phase = .error("Preciso do Node.js instalado no Mac pra funcionar.")
            return
        }
        let support = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/EchoVolume")
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        let logURL = support.appendingPathComponent("server.log")
        if !FileManager.default.fileExists(atPath: logURL.path) {
            FileManager.default.createFile(atPath: logURL.path, contents: nil)
        }
        let logHandle = try? FileHandle(forWritingTo: logURL)
        logHandle?.seekToEndOfFile()

        let p = Process()
        p.executableURL = URL(fileURLWithPath: node)
        p.arguments = [script.path]
        p.currentDirectoryURL = script.deletingLastPathComponent()
        p.standardOutput = logHandle
        p.standardError = logHandle
        p.terminationHandler = { [weak self] _ in
            Task { @MainActor in
                guard let self, !self.quitting else { return }
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                self.startServerIfNeeded()
            }
        }
        do {
            try p.run()
            server = p
        } catch {
            store.phase = .error("Não consegui ligar o motorzinho: \(error.localizedDescription)")
        }
    }
}

// MARK: - HUD flutuante

@MainActor
final class HUD {
    private var panel: NSPanel?
    private var hideWork: DispatchWorkItem?

    func show(name: String, level: Int, colors: [Color]) {
        let view = NSHostingView(rootView: HUDView(name: name, level: level, colors: colors))
        view.frame.size = view.fittingSize
        let p = panel ?? makePanel()
        p.contentView = view
        p.setContentSize(view.fittingSize)
        if let s = NSScreen.main?.visibleFrame {
            p.setFrameOrigin(NSPoint(x: s.midX - p.frame.width / 2, y: s.minY + 120))
        }
        if !p.isVisible {
            p.alphaValue = 0
            p.orderFrontRegardless()
        }
        NSAnimationContext.runAnimationGroup { $0.duration = 0.12; p.animator().alphaValue = 1 }
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak p] in
            guard let p else { return }
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.35; p.animator().alphaValue = 0 },
                                                 completionHandler: { p.orderOut(nil) })
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3, execute: work)
    }

    private func makePanel() -> NSPanel {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .statusBar
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel = p
        return p
    }
}

// MARK: - atalhos globais (Carbon, não precisa de permissão de acessibilidade)

final class HotKeys {
    enum Key: UInt32 { case up = 1, down, mute }
    nonisolated(unsafe) static var handler: ((Key) -> Void)?
    private var refs: [EventHotKeyRef?] = []

    init(_ h: @escaping (Key) -> Void) {
        HotKeys.handler = h
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            if let k = HotKeys.Key(rawValue: id.id) {
                DispatchQueue.main.async { HotKeys.handler?(k) }
            }
            return noErr
        }, 1, &spec, nil, nil)

        let mods = UInt32(cmdKey | optionKey)
        let keys: [(Key, Int)] = [(.up, kVK_UpArrow), (.down, kVK_DownArrow), (.mute, kVK_ANSI_M)]
        for (k, code) in keys {
            var ref: EventHotKeyRef?
            RegisterEventHotKey(UInt32(code), mods, EventHotKeyID(signature: OSType(0x4543_5648), id: k.rawValue),
                                GetApplicationEventTarget(), 0, &ref)
            refs.append(ref)
        }
    }
}
