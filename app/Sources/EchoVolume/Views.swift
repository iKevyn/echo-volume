import SwiftUI
import ServiceManagement

// paleta fofinha: um par de cores por Alexa
enum Palette {
    static let pairs: [[Color]] = [
        [Color(red: 0.04, green: 0.61, blue: 0.86), Color(red: 0.04, green: 0.61, blue: 0.86)], // azul Alexa sólido
        [Color(red: 1.00, green: 0.58, blue: 0.72), Color(red: 1.00, green: 0.74, blue: 0.52)], // rosa → pêssego
        [Color(red: 0.40, green: 0.86, blue: 0.72), Color(red: 0.42, green: 0.74, blue: 1.00)], // menta → azul
        [Color(red: 0.73, green: 0.58, blue: 1.00), Color(red: 1.00, green: 0.60, blue: 0.85)], // lilás → rosa
        [Color(red: 1.00, green: 0.78, blue: 0.36), Color(red: 1.00, green: 0.55, blue: 0.48)], // limão → coral
    ]
    static func pair(for d: Device, in list: [Device]) -> [Color] {
        let i = list.firstIndex(of: d) ?? 0
        return pairs[i % pairs.count]
    }
}

extension Font {
    static func cute(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

struct RootView: View {
    @ObservedObject var store: Store
    var openLogin: (URL) -> Void

    var body: some View {
        Group {
            switch store.phase {
            case .ready:
                if store.devices.isEmpty {
                    MessageView(symbol: "magnifyingglass", title: "Nenhuma Alexa por aqui",
                                text: "Não achei nenhum Echo nessa conta. Confere se é a conta certa da Amazon.",
                                button: "Procurar de novo") { Task { await store.refreshStatus() } }
                } else {
                    ReadyView(store: store)
                }
            case .login(let url):
                LoginView(store: store, url: url, open: openLogin)
            case .starting:
                LoadingView(text: "Acordando as Alexas…")
            case .offline:
                LoadingView(text: "Ligando o motorzinho…")
            case .error(let msg):
                MessageView(symbol: "exclamationmark.bubble.fill", title: "Ops, deu ruim",
                            text: msg, button: "Tentar de novo") { Task { await store.retry() } }
            }
        }
        .frame(width: 320)
    }
}

// MARK: - tela principal

struct ReadyView: View {
    @ObservedObject var store: Store

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                EchoDotView(size: 22)
                Text("Echo Volume").font(.cute(14, .bold))
                Spacer()
                if let p = store.problem {
                    Label(p, systemImage: "wifi.exclamationmark")
                        .font(.cute(10, .medium)).foregroundStyle(.orange).lineLimit(1)
                } else {
                    HStack(spacing: 4) {
                        Circle().fill(.green).frame(width: 6, height: 6)
                        Text("conectado").font(.cute(11)).foregroundStyle(.secondary)
                    }
                }
            }

            if let d = store.current {
                HeroCard(store: store, device: d, colors: Palette.pair(for: d, in: store.devices))
            }

            AskCard(store: store)
            Divider().opacity(0.5)
            BluetoothCard(store: store)
            Divider().opacity(0.5)

            Footer(store: store)
        }
        .padding(14)
    }
}

struct HeroCard: View {
    @ObservedObject var store: Store
    let device: Device
    let colors: [Color]

    var body: some View {
        let lvl = store.level(device)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                EchoDotView(size: 46, glow: Double(lvl) / 10)
                VStack(alignment: .leading, spacing: 2) {
                    Text(device.name).font(.cute(14, .semibold)).lineLimit(1)
                    Text(Mood.word(lvl)).font(.cute(12)).opacity(0.85)
                        .contentTransition(.opacity)
                }
                Spacer()
                HStack(alignment: .firstTextBaseline, spacing: 1) {
                    Text("\(lvl)").font(.cute(38, .heavy)).monospacedDigit()
                        .contentTransition(.numericText(value: Double(lvl)))
                    Text("/10").font(.cute(13, .semibold)).opacity(0.7)
                }
            }

            ChunkySlider(level: lvl) { store.set(device.serial, level: $0) }

            MediaRow(store: store, serial: device.serial)

            HStack(spacing: 10) {
                RoundButton(symbol: "minus", help: "Diminuir (⌥⌘↓)") { store.set(device.serial, level: lvl - 1) }
                RoundButton(symbol: lvl == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill",
                            help: "Mudo (⌥⌘M)", wide: true,
                            label: lvl == 0 ? "voltar som" : "silenciar") { store.toggleMute(device.serial) }
                RoundButton(symbol: "plus", help: "Aumentar (⌥⌘↑)") { store.set(device.serial, level: lvl + 1) }
            }
        }
        .foregroundStyle(.white)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                .shadow(color: colors[0].opacity(0.35), radius: 10, y: 4)
        )
        .animation(.spring(response: 0.3, dampingFraction: 0.75), value: lvl)
    }
}

struct ChunkySlider: View {
    let level: Int
    var onChange: (Int) -> Void

    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            let knob: CGFloat = 24
            let frac = CGFloat(level) / 10
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.28))
                Capsule().fill(.white.opacity(0.9))
                    .frame(width: level == 0 ? 0 : knob + (w - knob) * frac)
                ForEach(1..<10, id: \.self) { i in
                    Circle().fill(.black.opacity(0.12)).frame(width: 4, height: 4)
                        .offset(x: knob / 2 + (w - knob) * CGFloat(i) / 10 - 2)
                }
                Circle().fill(.white)
                    .overlay(Circle().stroke(.black.opacity(0.06), lineWidth: 1))
                    .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                    .frame(width: knob, height: knob)
                    .offset(x: (w - knob) * frac)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                let raw = (v.location.x - knob / 2) / max(1, w - knob) * 10
                let new = max(0, min(10, Int(raw.rounded())))
                if new != level {
                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                    onChange(new)
                }
            })
        }
        .frame(height: 24)
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: level)
        .accessibilityElement()
        .accessibilityLabel("Volume")
        .accessibilityValue("\(level) de 10")
        .accessibilityAdjustableAction { dir in
            onChange(dir == .increment ? level + 1 : level - 1)
        }
    }
}

struct RoundButton: View {
    let symbol: String
    var help: String = ""
    var wide = false
    var label: String? = nil
    let action: () -> Void
    @StateObject private var ui = UIFlags()

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 13, weight: .bold))
                if let label { Text(label).font(.cute(12, .semibold)) }
            }
            .frame(maxWidth: wide ? .infinity : nil)
            .frame(width: wide ? nil : 34, height: 34)
            .background(Capsule().fill(.white.opacity(ui.hover ? 0.38 : 0.24)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { ui.hover = $0 }
    }
}

struct DeviceRow: View {
    @ObservedObject var store: Store
    let device: Device
    let colors: [Color]
    let selected: Bool
    @StateObject private var ui = UIFlags()

    var body: some View {
        let lvl = store.level(device)
        HStack(spacing: 10) {
            ZStack {
                Circle().fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: Mood.symbol(device)).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
            }
            .frame(width: 32, height: 32)
            .saturation(device.online ? 1 : 0)

            VStack(alignment: .leading, spacing: 1) {
                Text(device.name).font(.cute(13, .medium)).lineLimit(1)
                Text(device.online ? (device.group ? "grupo · \(Mood.word(lvl))" : Mood.word(lvl)) : "dormindo (offline)")
                    .font(.cute(11)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            if device.online {
                LevelDots(level: lvl, color: colors[0])
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(selected ? colors[0].opacity(0.18) : (ui.hover ? Color.primary.opacity(0.06) : .clear))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(selected ? colors[0].opacity(0.5) : .clear, lineWidth: 1)
        )
        .opacity(device.online ? 1 : 0.55)
        .contentShape(Rectangle())
        .onHover { ui.hover = $0 }
        .onTapGesture {
            guard device.online else { return }
            withAnimation(.spring(response: 0.3)) { store.selected = device.serial }
        }
        .help(device.online ? "Clica pra controlar essa Alexa" : "Essa Alexa tá offline")
    }
}

struct LevelDots: View {
    let level: Int
    let color: Color
    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<10, id: \.self) { i in
                Capsule()
                    .fill(i < level ? color : Color.primary.opacity(0.12))
                    .frame(width: 3, height: 6 + CGFloat(i) * 0.9)
            }
        }
        .frame(height: 16, alignment: .bottom)
        .animation(.easeOut(duration: 0.2), value: level)
    }
}

struct Footer: View {
    @ObservedObject var store: Store
    @StateObject private var ui = UIFlags(launch: SMAppService.mainApp.status == .enabled)

    var body: some View {
        HStack(spacing: 6) {
            Group {
                Text("⌥⌘↑↓").font(.cute(10, .semibold))
                Text("volume ·").font(.cute(10))
                Text("⌥⌘M").font(.cute(10, .semibold))
                Text("mudo ·").font(.cute(10))
                Text("rola no ícone").font(.cute(10))
            }
            .foregroundStyle(.secondary)
            Spacer()
            Menu {
                Button("Atualizar lista") { Task { await store.refreshStatus() } }
                Toggle("Abrir quando ligar o Mac", isOn: Binding(
                    get: { ui.launch },
                    set: { on in
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        } catch {}
                        ui.launch = SMAppService.mainApp.status == .enabled
                    }))
                Divider()
                Button("Sair da conta Amazon") { Task { await store.logout() } }
                Button("Fechar Echo Volume") { NSApp.terminate(nil) }
            } label: {
                Image(systemName: "gearshape.fill").foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.top, 2)
    }
}

// MARK: - login, loading, mensagens

struct RingLogo: View {
    var size: CGFloat
    var spin = false
    @StateObject private var ui = UIFlags()
    var body: some View {
        ZStack {
            Circle()
                .stroke(AngularGradient(colors: [.cyan, .blue, .purple, .pink, .cyan], center: .center),
                        lineWidth: size * 0.16)
                .rotationEffect(.degrees(ui.angle))
            Circle().fill(LinearGradient(colors: [.cyan, .blue], startPoint: .top, endPoint: .bottom))
                .frame(width: size * 0.34, height: size * 0.34)
        }
        .frame(width: size, height: size)
        .onAppear {
            guard spin else { return }
            withAnimation(.linear(duration: 2.4).repeatForever(autoreverses: false)) { ui.angle = 360 }
        }
    }
}

struct LoginView: View {
    @ObservedObject var store: Store
    let url: URL
    let open: (URL) -> Void

    var body: some View {
        VStack(spacing: 14) {
            EchoDotView(size: 72, glow: 1)
                .padding(.top, 8)
            Text("Oi! Bora conectar tua Alexa").font(.cute(17, .bold)).multilineTextAlignment(.center)
            Text("Entra na tua conta Amazon uma vezinha só. Depois eu lembro sozinho e tu controla o volume direto daqui.")
                .font(.cute(12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                store.waitingLogin = true
                open(url)
            } label: {
                Text(store.waitingLogin ? "Abrir login de novo" : "Entrar na Amazon")
                    .font(.cute(14, .semibold)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).frame(height: 40)
                    .background(Capsule().fill(LinearGradient(colors: [.cyan, .blue], startPoint: .leading, endPoint: .trailing)))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)

            if store.waitingLogin {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("esperando tu entrar no Safari…").font(.cute(11)).foregroundStyle(.secondary)
                }
            }
            Label("O login abre no Safari e fica salvo só neste Mac", systemImage: "lock.fill")
                .font(.cute(10)).foregroundStyle(.tertiary)
        }
        .padding(20)
    }
}

struct LoadingView: View {
    let text: String
    var body: some View {
        VStack(spacing: 14) {
            RingLogo(size: 48, spin: true).shadow(color: .cyan.opacity(0.4), radius: 10)
            Text(text).font(.cute(13, .medium)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
    }
}

struct MessageView: View {
    let symbol: String
    let title: String
    let text: String
    let button: String
    let action: () -> Void
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 30)).foregroundStyle(.pink)
            Text(title).font(.cute(15, .bold))
            Text(text).font(.cute(12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button(button, action: action).controlSize(.large).buttonStyle(.borderedProminent).tint(.blue)
            Button("Fechar Echo Volume") { NSApp.terminate(nil) }.buttonStyle(.link).font(.cute(11))
        }
        .padding(22)
    }
}

// MARK: - HUD (aparece quando muda o volume com atalho ou rodinha)

struct HUDView: View {
    let name: String
    let level: Int
    let colors: [Color]
    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: level == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
            }
            .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(name).font(.cute(12, .semibold)).lineLimit(1)
                    Spacer()
                    Text("\(level)").font(.cute(13, .heavy)).monospacedDigit()
                }
                HStack(spacing: 3) {
                    ForEach(0..<10, id: \.self) { i in
                        Capsule().fill(i < level ? AnyShapeStyle(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)) : AnyShapeStyle(Color.primary.opacity(0.12)))
                            .frame(height: 6)
                    }
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(width: 260)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

final class UIFlags: ObservableObject {
    @Published var hover = false
    @Published var launch = false
    @Published var angle: Double = 0
    init(launch: Bool = false) { self.launch = launch }
}

// Echo Dot (bolinha de tecido com o anel de luz embaixo); glow 0...1 = intensidade do anel
struct EchoDotView: View {
    var size: CGFloat
    var glow: Double = 1

    var body: some View {
        Canvas { ctx, sz in
            let w = sz.width
            let r = w * 0.46
            let c = CGPoint(x: w / 2, y: w * 0.47)
            let flatY = c.y + r * 0.88
            let sphere = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))

            var g = ctx
            g.clip(to: Path(CGRect(x: 0, y: 0, width: w, height: flatY)))
            g.fill(sphere, with: .linearGradient(
                Gradient(colors: [Color(red: 0.40, green: 0.42, blue: 0.48), Color(red: 0.17, green: 0.18, blue: 0.22)]),
                startPoint: CGPoint(x: c.x, y: c.y - r), endPoint: CGPoint(x: c.x, y: flatY)))
            // brilho do tecido
            g.fill(Path(ellipseIn: CGRect(x: c.x - r * 0.55, y: c.y - r * 0.85, width: r * 0.9, height: r * 0.5)),
                   with: .color(.white.opacity(0.12)))
            // botões em cima
            for dx in [-0.22, 0.22] {
                let bx = c.x + r * dx, by = c.y - r * 0.6
                g.fill(Path(ellipseIn: CGRect(x: bx - r * 0.07, y: by - r * 0.045, width: r * 0.14, height: r * 0.09)),
                       with: .color(.white.opacity(0.28)))
            }
            // anel de luz
            var ring = g
            ring.clip(to: sphere)
            let band = Path(CGRect(x: 0, y: flatY - r * 0.2, width: w, height: r * 0.2))
            ring.fill(band, with: .color(Color(red: 0.12, green: 0.13, blue: 0.16)))
            ring.opacity = 0.25 + 0.75 * glow
            ring.fill(band, with: .linearGradient(
                Gradient(colors: [Color(red: 0.2, green: 0.9, blue: 1), Color(red: 0.25, green: 0.55, blue: 1), Color(red: 0.2, green: 0.9, blue: 1)]),
                startPoint: CGPoint(x: 0, y: flatY), endPoint: CGPoint(x: w, y: flatY)))
        }
        .frame(width: size, height: size)
        .shadow(color: Color(red: 0.2, green: 0.85, blue: 1).opacity(0.55 * glow), radius: size * 0.12, y: size * 0.18)
        .animation(.easeOut(duration: 0.25), value: glow)
    }
}

/// O que está tocando na Alexa + voltar / pausar / pular.
struct MediaRow: View {
    @ObservedObject var store: Store
    let serial: String
    @StateObject private var player = PlayerStore()

    var body: some View {
        let info = player.info
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(info?.hasMedia == true ? (info?.title ?? "Tocando") : "Nada tocando")
                    .font(.cute(12, .semibold)).lineLimit(1)
                if let sub = info?.hasMedia == true ? (info?.artist ?? info?.provider) : nil {
                    Text(sub).font(.cute(11)).opacity(0.8).lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            RoundButton(symbol: "backward.fill", help: "Voltar") { player.send("previous", store, serial: serial) }
            RoundButton(symbol: info?.playing == true ? "pause.fill" : "play.fill",
                        help: info?.playing == true ? "Pausar" : "Tocar") {
                player.send(info?.playing == true ? "pause" : "play", store, serial: serial)
            }
            RoundButton(symbol: "forward.fill", help: "Pular") { player.send("next", store, serial: serial) }
        }
        .task(id: serial) {
            // atualiza enquanto o popover está aberto
            while !Task.isCancelled {
                await player.load(store, serial: serial)
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
    }
}
