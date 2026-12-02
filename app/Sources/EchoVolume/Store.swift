import Foundation
import AppKit

struct Device: Codable, Identifiable, Equatable {
    let serial: String
    let name: String
    let family: String?
    let type: String?
    let online: Bool
    let group: Bool
    var volume: Int?
    var muted: Bool
    var id: String { serial }
}

private struct DevicesResp: Codable { let devices: [Device] }
private struct StatusResp: Codable { let state: String; let error: String?; let loginUrl: String }

@MainActor
final class Store: ObservableObject {
    enum Phase: Equatable { case starting, login(URL), ready, error(String), offline }

    @Published var phase: Phase = .starting
    @Published var devices: [Device] = []
    @Published var selected: String? {
        didSet { UserDefaults.standard.set(selected, forKey: "selected") }
    }
    @Published var problem: String?
    @Published var waitingLogin = false
    @Published var cmdStatus: CmdStatus = .idle
    @Published var bt: [BTDevice] = []
    @Published var btLoaded = false
    @Published var btBusy = false
    @Published var btMessage: String?

    var onLevelChange: ((Device) -> Void)?

    private let base = URL(string: "http://127.0.0.1:37641")!
    private var pending: [String: Task<Void, Never>] = [:]
    private var lastNonZero: [String: Int] = [:]

    init() {
        selected = UserDefaults.standard.string(forKey: "selected")
    }

    var current: Device? {
        devices.first { $0.serial == selected }
            ?? devices.first { $0.online && !$0.group }
            ?? devices.first
    }

    func level(_ d: Device) -> Int {
        if d.muted { return 0 }
        return Int((Double(d.volume ?? 0) / 10).rounded())
    }

    // MARK: rede

    func getJSON<T: Decodable>(_ path: String) async throws -> T { try await get(path) }
    func postJSON(_ path: String, _ body: [String: Any]) async throws { try await post(path, body) }

    private func get<T: Decodable>(_ path: String) async throws -> T {
        var req = URLRequest(url: URL(string: path, relativeTo: base)!)
        req.timeoutInterval = 15
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func post(_ path: String, _ body: [String: Any]) async throws {
        var req = URLRequest(url: URL(string: path, relativeTo: base)!)
        req.httpMethod = "POST"
        req.timeoutInterval = 15
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (_, resp) = try await URLSession.shared.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
    }

    func refreshStatus() async {
        do {
            let s: StatusResp = try await get("/status")
            switch s.state {
            case "ready":
                waitingLogin = false
                await loadDevices(refresh: true)
                if phase != .ready { phase = .ready }
            case "login":
                if let u = URL(string: s.loginUrl) { phase = .login(u) }
            case "error":
                phase = .error(s.error ?? "Algo deu errado")
            default:
                phase = .starting
            }
        } catch {
            if phase != .ready { phase = .offline }
        }
    }

    func loadDevices(refresh: Bool) async {
        do {
            let r: DevicesResp = try await get("/devices" + (refresh ? "?refresh=1" : ""))
            var list = r.devices
            for i in list.indices where pending[list[i].serial] != nil {
                if let old = devices.first(where: { $0.serial == list[i].serial }) {
                    list[i].volume = old.volume
                    list[i].muted = old.muted
                }
            }
            devices = list
            if selected == nil || !devices.contains(where: { $0.serial == selected }) {
                selected = current?.serial
            }
        } catch {}
    }

    // MARK: volume

    func set(_ serial: String, level newLevel: Int, immediate: Bool = false) {
        let lvl = max(0, min(10, newLevel))
        guard let i = devices.firstIndex(where: { $0.serial == serial }), devices[i].online else { return }
        if self.level(devices[i]) == lvl && !immediate { onLevelChange?(devices[i]); return }
        devices[i].volume = lvl * 10
        devices[i].muted = false
        if lvl > 0 { lastNonZero[serial] = lvl }
        onLevelChange?(devices[i])

        pending[serial]?.cancel()
        pending[serial] = Task { [weak self] in
            if !immediate { try? await Task.sleep(nanoseconds: 350_000_000) }
            if Task.isCancelled { return }
            guard let self else { return }
            do {
                try await self.post("/volume", ["serial": serial, "volume": lvl * 10])
                self.problem = nil
            } catch {
                self.problem = "Não consegui falar com essa Alexa agora"
            }
            self.pending[serial] = nil
        }
    }

    func bump(_ delta: Int) {
        guard let d = current else { return }
        set(d.serial, level: level(d) + delta)
    }

    func toggleMute(_ serial: String? = nil) {
        let d = serial.flatMap { s in devices.first { $0.serial == s } } ?? current
        guard let d else { return }
        let l = level(d)
        if l > 0 {
            lastNonZero[d.serial] = l
            set(d.serial, level: 0, immediate: true)
        } else {
            set(d.serial, level: lastNonZero[d.serial] ?? 4, immediate: true)
        }
    }

    func logout() async {
        try? await post("/logout", [:])
        devices = []
        phase = .starting
    }

    func retry() async {
        try? await post("/restart", [:])
        phase = .starting
    }
}

enum Mood {
    static func word(_ level: Int) -> String {
        switch level {
        case 0: return "silêncio"
        case 1...2: return "sussurrinho"
        case 3...4: return "de boa"
        case 5...6: return "animadinha"
        case 7...8: return "festinha"
        default: return "no talo!"
        }
    }

    static func symbol(_ d: Device) -> String {
        if d.group { return "hifispeaker.2.fill" }
        switch d.family ?? "" {
        case "KNIGHT": return "play.rectangle.fill"
        case "ECHO", "ROOK": return "homepod.mini.fill"
        default: return "speaker.wave.2.fill"
        }
    }
}

// MARK: mídia tocando na Alexa (pausar / pular / voltar)

struct PlayerInfo: Codable, Equatable {
    let state: String?
    let title: String?
    let artist: String?
    let provider: String?
    var playing: Bool { state == "PLAYING" }
    var hasMedia: Bool { state != nil && state != "IDLE" }
}

@MainActor
final class PlayerStore: ObservableObject {
    @Published var info: PlayerInfo?
    private var optimisticUntil = Date.distantPast

    /// Spotify Connect na Echo: a Amazon não conta o que toca, então o Spotify
    /// do Mac (que controla a sessão Connect) responde e recebe os comandos.
    private(set) var viaSpotify = false

    func load(_ store: Store, serial: String) async {
        guard Date() > optimisticUntil else { return }
        let p: PlayerInfo? = try? await store.getJSON("/player?serial=\(serial)")
        if let p, p.hasMedia { viaSpotify = false; info = p; return }
        if let s = Spotify.state() { viaSpotify = true; info = s; return }
        viaSpotify = false
        info = p
    }

    func send(_ action: String, _ store: Store, serial: String) {
        if viaSpotify {
            if let i = info, action == "play" || action == "pause" {
                info = PlayerInfo(state: action == "play" ? "PLAYING" : "PAUSED",
                                  title: i.title, artist: i.artist, provider: i.provider)
            }
            Spotify.run(action)
            Task {
                try? await Task.sleep(nanoseconds: 600_000_000)
                await load(store, serial: serial)
            }
            return
        }
        // resposta imediata no botão; a Alexa demora ~1s pra contar o estado novo
        if let i = info, action == "play" || action == "pause" {
            info = PlayerInfo(state: action == "play" ? "PLAYING" : "PAUSED",
                              title: i.title, artist: i.artist, provider: i.provider)
            optimisticUntil = Date().addingTimeInterval(2.5)
        }
        Task {
            do {
                try await store.postJSON("/player", ["serial": serial, "action": action])
                store.problem = nil
            } catch {
                store.problem = "A Alexa não respondeu"
            }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            optimisticUntil = .distantPast
            await load(store, serial: serial)
        }
    }
}

enum Spotify {
    static var running: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: "com.spotify.client").isEmpty
    }

    /// nil quando o Spotify está fechado ou parado.
    static func state() -> PlayerInfo? {
        guard running else { return nil }
        let src = """
        tell application "Spotify"
            set st to player state as string
            if st is "stopped" then return "stopped"
            return st & linefeed & (name of current track) & linefeed & (artist of current track)
        end tell
        """
        guard let out = NSAppleScript(source: src)?.executeAndReturnError(nil).stringValue,
              out != "stopped" else { return nil }
        let parts = out.components(separatedBy: "\n")
        guard parts.count >= 3 else { return nil }
        return PlayerInfo(state: parts[0] == "playing" ? "PLAYING" : "PAUSED",
                          title: parts[1], artist: parts[2], provider: "Spotify")
    }

    static func run(_ action: String) {
        let verb: String
        switch action {
        case "play": verb = "play"
        case "pause": verb = "pause"
        case "next": verb = "next track"
        case "previous": verb = "previous track"
        default: return
        }
        _ = NSAppleScript(source: "tell application \"Spotify\" to \(verb)")?.executeAndReturnError(nil)
    }
}
