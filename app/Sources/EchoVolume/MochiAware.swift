import AppKit
import Combine

/// Esconde o ícone da menu bar enquanto o Mochi (fork do Vorssaint) está
/// aberto: o conteúdo deste app aparece na ilha dele (página Início).
/// Volta sozinho quando o Mochi fecha. Opcional (desligado por padrão), pra ligar:
/// `defaults write <bundle> esconderComMochi -bool true`.
final class MochiAware: ObservableObject {
    static let shared = MochiAware()
    static let bundleIDs: Set<String> = ["com.vorssaint.utils.dev"]

    @Published var showIcon: Bool
    /// Pra apps AppKit (NSStatusItem): chamado a cada mudança.
    var onChange: ((Bool) -> Void)?
    private var watch: AnyCancellable?

    private init() {
        showIcon = !Self.shouldHide
        // Avisos de abrir/fechar do NSWorkspace não chegam pra apps de menu bar
        // (LSUIElement) como o Mochi; a lista de apps abertos (KVO) sim.
        watch = NSWorkspace.shared.publisher(for: \.runningApplications)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.update() }
    }

    static var shouldHide: Bool {
        guard UserDefaults.standard.object(forKey: "esconderComMochi") as? Bool ?? false else { return false }
        return NSWorkspace.shared.runningApplications.contains {
            Self.bundleIDs.contains($0.bundleIdentifier ?? "") && !$0.isTerminated
        }
    }

    func update() {
        let show = !Self.shouldHide
        if show != showIcon { showIcon = show }
        if let onChange { onChange(show) } else { Self.setStatusItemsVisible(show) }
    }

    /// Apps SwiftUI (MenuBarExtra): o NSStatusItem fica na janela da barra;
    /// some/volta com isVisible em vez de remover (isInserted não recoloca).
    /// Guardados na primeira vez: um item invisível sai de NSApp.windows.
    private static var swiftUIItems: [NSStatusItem] = []

    static func setStatusItemsVisible(_ show: Bool) {
        for window in NSApp.windows where String(describing: type(of: window)).contains("StatusBarWindow") {
            if let item = window.value(forKey: "statusItem") as? NSStatusItem,
               !swiftUIItems.contains(where: { $0 === item }) {
                swiftUIItems.append(item)
            }
        }
        for item in swiftUIItems where item.isVisible != show { item.isVisible = show }
    }

    /// Chame uma vez depois que o app subir (o MenuBarExtra cria o item depois do init).
    func start() {
        for delay in [0.5, 2.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.update() }
        }
    }
}
