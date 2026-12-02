import Foundation
import AppKit
import CoreAudio

struct BTDevice: Codable, Identifiable, Equatable {
    let address: String
    let name: String
    let connected: Bool
    var id: String { address }
}
private struct BTResp: Codable { let devices: [BTDevice] }

enum CmdStatus: Equatable { case idle, sending, sent, failed }

// MARK: - comandos de texto e Bluetooth

@MainActor
extension Store {
    func sendCommand(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, let d = current else { return }
        cmdStatus = .sending
        Task {
            do {
                try await postJSON("/command", ["serial": d.serial, "text": t])
                cmdStatus = .sent
            } catch {
                cmdStatus = .failed
            }
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if cmdStatus != .sending { cmdStatus = .idle }
        }
    }

    var macBT: BTDevice? {
        if let a = UserDefaults.standard.string(forKey: "btAddress"), let d = bt.first(where: { $0.address == a }) { return d }
        let me = (Host.current().localizedName ?? "").lowercased()
        if !me.isEmpty, let d = bt.first(where: { $0.name.lowercased() == me || $0.name.lowercased().contains(me) || me.contains($0.name.lowercased()) }) { return d }
        let macs = bt.filter { $0.name.lowercased().contains("mac") }
        return macs.count == 1 ? macs[0] : nil
    }

    func chooseMac(_ d: BTDevice) {
        UserDefaults.standard.set(d.address, forKey: "btAddress")
        objectWillChange.send()
    }

    func loadBluetooth() async {
        guard phase == .ready, let d = current else { return }
        do {
            let r: BTResp = try await getJSON("/bluetooth?serial=\(d.serial)")
            bt = r.devices
            btLoaded = true
        } catch {}
    }

    func toggleBluetooth() {
        guard let echo = current, let mac = macBT, !btBusy else { return }
        let connect = !mac.connected
        btBusy = true
        btMessage = connect ? "conectando no Echo…" : "desconectando…"
        Task {
            do {
                try await postJSON("/bluetooth", ["serial": echo.serial, "address": mac.address, "connect": connect])
                if connect {
                    let before = Set(AudioOut.devices().filter { AudioOut.hasOutput($0) && AudioOut.isBluetooth($0) })
                    let terms = ["echo", "alexa", echo.name.lowercased()] + echo.name.lowercased().split(separator: " ").filter { $0.count > 3 }.map(String.init)
                    var switched = false
                    for i in 0..<60 {
                        try? await Task.sleep(nanoseconds: 500_000_000)
                        if AudioOut.switchToEcho(terms: terms, before: before, allowNew: i >= 4) { switched = true; break }
                    }
                    btMessage = switched ? "som do Mac tá saindo no Echo" : "conectou, escolhe o Echo na saída de som do Mac"
                } else {
                    btMessage = "som voltou pro Mac"
                }
            } catch {
                btMessage = "não rolou, confere se o Bluetooth do Mac tá ligado"
            }
            await loadBluetooth()
            btBusy = false
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if !btBusy { btMessage = nil }
        }
    }
}

// MARK: - saída de áudio do Mac (CoreAudio)

enum AudioOut {
    private static let system = AudioObjectID(kAudioObjectSystemObject)

    private static func address(_ sel: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: sel, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    static func devices() -> [AudioDeviceID] {
        var addr = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &addr, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    static func name(_ id: AudioDeviceID) -> String {
        var addr = address(kAudioObjectPropertyName)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &name) == noErr, let n = name else { return "" }
        return n.takeRetainedValue() as String
    }

    static func hasOutput(_ id: AudioDeviceID) -> Bool {
        var addr = address(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(id, &addr, 0, nil, &size) == noErr && size > 0
    }

    static func setDefault(_ id: AudioDeviceID) {
        var dev = id
        for sel in [kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDefaultSystemOutputDevice] {
            var addr = address(sel)
            AudioObjectSetPropertyData(system, &addr, 0, nil, UInt32(MemoryLayout<AudioDeviceID>.size), &dev)
        }
    }

    static func isBluetooth(_ id: AudioDeviceID) -> Bool {
        var addr = address(kAudioDevicePropertyTransportType)
        var t: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &t) == noErr else { return false }
        return t == kAudioDeviceTransportTypeBluetooth || t == kAudioDeviceTransportTypeBluetoothLE
    }

    /// saída Bluetooth do Echo: nome com echo/alexa/nome do device; senão, uma saída BT nova que apareceu depois do conectar
    static func switchToEcho(terms: [String], before: Set<AudioDeviceID>, allowNew: Bool) -> Bool {
        let bt = devices().filter { hasOutput($0) && isBluetooth($0) }
        let match = bt.first { id in
            let n = name(id).lowercased()
            return terms.contains { !$0.isEmpty && n.contains($0) }
        }
        let fresh = allowNew ? bt.first { !before.contains($0) } : nil
        guard let id = match ?? fresh else { return false }
        setDefault(id)
        return true
    }

    static func defaultOutput() -> AudioDeviceID? {
        var addr = address(kAudioHardwarePropertyDefaultOutputDevice)
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &id) == noErr, id != 0 else { return nil }
        return id
    }

    /// o som do Mac tá saindo no Echo agora? (saída padrão = Bluetooth com nome echo/alexa/nome do device)
    static func outputIsEcho(deviceName: String?) -> Bool {
        guard let id = defaultOutput(), isBluetooth(id) else { return false }
        let n = name(id).lowercased()
        let dn = (deviceName ?? "").lowercased()
        let terms = ["echo", "alexa", dn] + dn.split(separator: " ").filter { $0.count > 3 }.map(String.init)
        return terms.contains { !$0.isEmpty && n.contains($0) }
    }

    /// avisa quando a saída padrão do Mac muda
    static func onDefaultOutputChange(_ cb: @escaping () -> Void) {
        var addr = address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(system, &addr, DispatchQueue.main) { _, _ in cb() }
    }

    /// procura uma saída cujo nome contenha algum dos termos e vira ela a saída padrão
    static func switchTo(nameContains terms: [String]) -> Bool {
        for id in devices() where hasOutput(id) {
            let n = name(id).lowercased()
            if terms.contains(where: { !$0.isEmpty && n.contains($0) }) {
                setDefault(id)
                return true
            }
        }
        return false
    }
}
