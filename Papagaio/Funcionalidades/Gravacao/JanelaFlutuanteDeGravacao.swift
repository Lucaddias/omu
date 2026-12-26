import AppKit
import QuartzCore
import SwiftUI

/// NSPanel flutuante permanece visível após desativação e acompanha todos os Spaces.
/// nonactivatingPanel com becomesKeyOnlyIfNeeded mantém o foco no outro app até a pessoa editar uma nota.
@MainActor
final class JanelaFlutuanteDeGravacao {
    private var painel: NSPanel?
    private var observadorAparencia: NSObjectProtocol?

    /// A moldura de antes de minimizar, para voltar exatamente ao mesmo lugar e tamanho ao restaurar.
    private var quadroAntesDeMinimizar: NSRect?

    /// Tamanho inicial: o "padrão" da `PainelFlutuanteDeGravacao`, com o campo
    /// de nota visível. Cabe folgado em qualquer Mac, inclusive num Air de 13".
    private static let tamanhoInicial = NSSize(width: 340, height: 100)

    /// Os limites do arraste continuam valendo com o painel minimizado.
    private static let tamanhoMinimo = NSSize(width: 252, height: 70)
    private static let tamanhoMaximo = NSSize(width: 620, height: 460)

    func exibir(
        gravador: GravadorViewModel, aoConcluir: @escaping () async -> Void, aoAbrirNoApp: @escaping () -> Void
    ) {
        if let painel {
            // A aparência pode ter mudado em Configurações desde a última vez que o painel apareceu —
            // sem atualizar aqui, ele ficava preso na aparência de quando nasceu até o app reiniciar.
            observarAparenciaSeNecessario()
            atualizarAparencia()
            aparecer(painel)
            return
        }

        observarAparenciaSeNecessario()

        quadroAntesDeMinimizar = nil

        let conteudo = PainelFlutuanteDeGravacao(
            gravador: gravador,
            aoConcluir: aoConcluir,
            aoAbrirNoApp: aoAbrirNoApp,
            aoAlternarTamanho: { [weak self] in self?.alternarTamanho() }
        )
        // Este painel tem seu próprio NSHostingView e precisa receber o tema escolhido separadamente.
        .preferredColorScheme(aparenciaAtual.esquemaPreferido)

        let novo = NSPanel(
            contentRect: NSRect(origin: .zero, size: Self.tamanhoInicial),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        novo.title = "Gravando".localized
        novo.titlebarAppearsTransparent = true
        novo.titleVisibility = .hidden
        novo.isMovableByWindowBackground = true
        novo.level = .floating
        novo.hidesOnDeactivate = false
        novo.becomesKeyOnlyIfNeeded = true
        novo.isReleasedWhenClosed = false
        novo.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        // Oculta os botões de tráfego para liberar espaço para o cronômetro na altura mínima.
        novo.standardWindowButton(.closeButton)?.isHidden = true
        novo.standardWindowButton(.miniaturizeButton)?.isHidden = true
        novo.standardWindowButton(.zoomButton)?.isHidden = true
        // Fixe minSize e maxSize antes de setFrame. Exceder o teto temporariamente travava o arraste da
        // janela.
        novo.minSize = Self.tamanhoMinimo
        novo.maxSize = Self.tamanhoMaximo
        // As cores do PapagaioTema são resolvidas pela NSAppearance do painel.
        novo.appearance = aparenciaAtual.nsAppearance
        let hospedeiro = NSHostingView(rootView: conteudo)
        // Quem manda no tamanho é a janela: sem isto, cada quadro da bola remede o painel inteiro.
        hospedeiro.sizingOptions = []
        novo.contentView = hospedeiro

        let destino = retanguloDeDestino(para: novo)

        novo.setFrame(destino, display: false)
        aparecer(novo)
        painel = novo
    }

    /// Entra sem pular na frente do que a pessoa está fazendo.
    private func aparecer(_ painel: NSPanel) {
        painel.alphaValue = 0
        painel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { contexto in
            contexto.duration = 0.22
            painel.animator().alphaValue = 1
        }
    }

    /// Lida direto do `UserDefaults`, e não via `@AppStorage`: esta classe não é uma `View`, e o painel
    /// pode ser mostrado sem que nenhuma tela SwiftUI esteja de olho nesse valor no momento.
    private var aparenciaAtual: AparenciaDoApp {
        let bruta = UserDefaults.standard.string(forKey: "aparenciaDoApp") ?? AparenciaDoApp.sistema.rawValue
        return AparenciaDoApp(rawValue: bruta) ?? .sistema
    }

    /// Atualiza o painel ao vivo quando o tema muda em Configurações. Não recria o `NSHostingView` :
    /// recriar perderia o foco do campo de nota no meio da gravação.
    private func atualizarAparencia() {
        guard let painel else { return }
        painel.appearance = aparenciaAtual.nsAppearance
        painel.viewsNeedDisplay = true
        painel.contentView?.needsDisplay = true
        painel.invalidateShadow()
        painel.displayIfNeeded()
    }

    private func observarAparenciaSeNecessario() {
        guard observadorAparencia == nil else { return }
        observadorAparencia = NotificationCenter.default.addObserver(
            forName: .aparenciaDoAppMudou, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.atualizarAparencia() }
        }
    }

    /// Sai da frente, mas guarda o lugar e o tamanho que a pessoa escolheu.
    func esconder() {
        painel?.orderOut(nil)
    }

    // MARK: - Minimizar / restaurar

    /// Chamado só pelo botão do próprio painel: tentar detectar isso sozinho por arrasto (borda da tela)
    /// já atrapalhou o arrasto normal e outras animações antes.
    private func alternarTamanho() {
        guard let painel else { return }
        let atual = painel.frame

        let destino: NSRect
        if atual.width <= Self.tamanhoMinimo.width + 12 {
            destino = quadroAntesDeMinimizar ?? retanguloDeDestino(para: painel)
        } else {
            quadroAntesDeMinimizar = atual
            guard let area = (painel.screen ?? NSScreen.main)?.visibleFrame else { return }
            let ladoEsquerdo = atual.midX < area.midX
            let altura = Self.tamanhoMinimo.height
            let y = min(max(atual.midY - altura / 2, area.minY), area.maxY - altura)
            destino = NSRect(
                x: ladoEsquerdo ? atual.minX : atual.maxX - Self.tamanhoMinimo.width,
                y: y,
                width: Self.tamanhoMinimo.width,
                height: altura
            )
        }

        NSAnimationContext.runAnimationGroup { contexto in
            contexto.duration = 0.22
            contexto.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            painel.animator().setFrame(destino, display: true)
        }
    }

    /// Canto inferior direito da tela onde está o cursor, com folga. A tela é a do cursor, e não a
    /// principal: em setup de dois monitores, a janela precisa nascer onde a pessoa está olhando.
    private func retanguloDeDestino(para painel: NSPanel) -> NSRect {
        let tela = NSScreen.screens.first {
            NSMouseInRect(NSEvent.mouseLocation, $0.frame, false)
        } ?? NSScreen.main

        guard let area = tela?.visibleFrame else {
            let atual = painel.frame
            return NSRect(
                x: atual.midX - Self.tamanhoInicial.width / 2,
                y: atual.midY - Self.tamanhoInicial.height / 2,
                width: Self.tamanhoInicial.width,
                height: Self.tamanhoInicial.height
            )
        }

        let folga: CGFloat = 24
        let origem = NSPoint(
            x: area.maxX - Self.tamanhoInicial.width - folga,
            y: area.minY + folga
        )
        return NSRect(origin: origem, size: Self.tamanhoInicial)
    }
}
