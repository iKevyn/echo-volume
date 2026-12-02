import SwiftUI

final class AskState: ObservableObject {
    @Published var text = ""
    @Published var showHelp = false
}

// MARK: - Fala com a Alexa

struct AskCard: View {
    @ObservedObject var store: Store
    @StateObject private var ui = AskState()
    private let chips = ["toca lofi", "pausa", "próxima", "boa noite"]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "bubble.left.and.text.bubble.right.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(LinearGradient(colors: [.cyan, .blue], startPoint: .leading, endPoint: .trailing))
                Text("Fala com a Alexa").font(.cute(12, .semibold))
                Spacer()
                statusLabel
            }

            HStack(spacing: 6) {
                TextField("ex: toca lofi, apaga a luz do quarto…", text: $ui.text)
                    .textFieldStyle(.plain)
                    .font(.cute(13))
                    .onSubmit(send)
                Button(action: send) {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(ui.text.trimmingCharacters(in: .whitespaces).isEmpty
                                         ? AnyShapeStyle(Color.secondary.opacity(0.4))
                                         : AnyShapeStyle(LinearGradient(colors: [.cyan, .blue], startPoint: .top, endPoint: .bottom)))
                }
                .buttonStyle(.plain)
                .disabled(ui.text.trimmingCharacters(in: .whitespaces).isEmpty)
                .help("Mandar (Enter)")
            }
            .padding(.leading, 12).padding(.trailing, 6)
            .frame(height: 36)
            .background(Capsule().fill(Color.primary.opacity(0.06)))

            HStack(spacing: 6) {
                ForEach(chips, id: \.self) { c in
                    Button { store.sendCommand(c) } label: {
                        Text(c).font(.cute(11, .medium))
                            .padding(.horizontal, 9).frame(height: 24)
                            .background(Capsule().fill(Color.primary.opacity(0.06)))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                }
            }
        }
    }

    @ViewBuilder var statusLabel: some View {
        switch store.cmdStatus {
        case .idle: EmptyView()
        case .sending:
            HStack(spacing: 4) { ProgressView().controlSize(.mini); Text("mandando…") }
                .font(.cute(10)).foregroundStyle(.secondary)
        case .sent:
            Label("a Alexa recebeu", systemImage: "checkmark.circle.fill")
                .font(.cute(10, .medium)).foregroundStyle(.green)
        case .failed:
            Label("não rolou", systemImage: "xmark.circle.fill")
                .font(.cute(10, .medium)).foregroundStyle(.orange)
        }
    }

    func send() {
        let t = ui.text
        guard !t.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        store.sendCommand(t)
        ui.text = ""
    }
}

// MARK: - Som do Mac no Echo (Bluetooth)

struct BluetoothCard: View {
    @ObservedObject var store: Store
    @StateObject private var ui = AskState()

    var body: some View {
        let mac = store.macBT
        let on = mac?.connected ?? false
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                ZStack {
                    Circle().fill(on
                        ? AnyShapeStyle(LinearGradient(colors: [.cyan, .blue], startPoint: .topLeading, endPoint: .bottomTrailing))
                        : AnyShapeStyle(Color.primary.opacity(0.08)))
                    Image(systemName: "laptopcomputer")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(on ? Color.white : Color.secondary)
                }
                .frame(width: 32, height: 32)

                VStack(alignment: .leading, spacing: 1) {
                    Text("Som do Mac no Echo").font(.cute(13, .medium))
                    Text(subtitle(mac: mac, on: on)).font(.cute(11)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)

                if mac != nil {
                    Button { store.toggleBluetooth() } label: {
                        Group {
                            if store.btBusy { ProgressView().controlSize(.small) }
                            else { Text(on ? "Desligar" : "Conectar").font(.cute(12, .semibold)) }
                        }
                        .foregroundStyle(on ? Color.primary : Color.white)
                        .padding(.horizontal, 12).frame(height: 28)
                        .background(Capsule().fill(on
                            ? AnyShapeStyle(Color.primary.opacity(0.08))
                            : AnyShapeStyle(LinearGradient(colors: [.cyan, .blue], startPoint: .leading, endPoint: .trailing))))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(store.btBusy)
                } else if store.btLoaded && !store.bt.isEmpty {
                    Menu("Qual é o Mac?") {
                        ForEach(store.bt) { d in Button(d.name) { store.chooseMac(d) } }
                    }
                    .menuStyle(.borderlessButton).fixedSize().font(.cute(12, .semibold))
                } else {
                    Button(ui.showHelp ? "Fechar" : "Como?") { withAnimation(.spring(response: 0.3)) { ui.showHelp.toggle() } }
                        .buttonStyle(.plain).font(.cute(12, .semibold)).foregroundStyle(.blue)
                }
            }

            if ui.showHelp && mac == nil {
                VStack(alignment: .leading, spacing: 6) {
                    step(1, "Liga o Bluetooth do Mac")
                    step(2, "Fala \u{201C}Alexa, emparelhar\u{201D}")
                    step(3, "No Mac, em Bluetooth, clica no Echo")
                    HStack {
                        Button("Abrir Bluetooth") {
                            if let u = URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings") { NSWorkspace.shared.open(u) }
                        }
                        Button("Já pareei") { Task { await store.loadBluetooth() } }
                    }
                    .controlSize(.small).padding(.top, 2)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.05)))
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    func subtitle(mac: BTDevice?, on: Bool) -> String {
        if let m = store.btMessage { return m }
        if !store.btLoaded { return "procurando…" }
        guard mac != nil else { return store.bt.isEmpty ? "pareia uma vez pra usar" : "escolhe teu Mac na lista" }
        return on ? "tocando pelo Echo" : "usa o Echo como caixa de som"
    }

    func step(_ n: Int, _ t: String) -> some View {
        HStack(spacing: 8) {
            Text("\(n)").font(.cute(10, .bold)).foregroundStyle(.white)
                .frame(width: 18, height: 18)
                .background(Circle().fill(LinearGradient(colors: [.cyan, .blue], startPoint: .top, endPoint: .bottom)))
            Text(t).font(.cute(12))
        }
    }
}
