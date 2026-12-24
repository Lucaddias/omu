import AVFoundation
import PapagaioCore
import SwiftUI
import UIKit

struct GravacaoIOSView: View {
    let store: OmuIOSStore
    let aoFechar: () -> Void

    @Environment(NavegadorIOS.self) private var navegador
    @Environment(\.dynamicTypeSize) private var tamanhoDoTexto
    @Environment(\.scenePhase) private var fase
    #if DEBUG
    @Environment(\.gravadorParaRetrato) private var gravadorParaRetrato
    #endif

    @State private var folha: FolhaDaGravacao?
    @State private var rascunho = RascunhoDaNotaIOS()
    @State private var operacaoEmCurso = false

    @State private var aguardandoAjustes = false
    @State private var retomadaFalhou = false
    @State private var tempoAoFinalizar: TimeInterval?
    @State private var valorAnteriorDoBloqueio: Bool?

    private var gravador: GravadorIOS {
        #if DEBUG
        if let gravadorParaRetrato { return gravadorParaRetrato }
        #endif
        return store.gravador
    }

    private var estadoVisivel: GravadorIOS.Estado {
        tempoAoFinalizar == nil ? gravador.estado : .encerrando
    }

    /// O que se espera entre um estado e outro.
    private var andamento: String? {
        switch estadoVisivel {
        case .iniciando: "Abrindo o microfone…"
        case .encerrando: "Guardando o áudio…"
        default: nil
        }
    }

    private var podeMinimizar: Bool { !operacaoEmCurso || gravador.estado == .iniciando }

    private var interrupcao: CapturaIOS.Interrupcao? {
        if case let .interrompido(motivo) = gravador.estado { return motivo }
        return nil
    }
    private var podeEditar: Bool { gravador.emCurso && gravador.estado != .encerrando && !operacaoEmCurso }

    var body: some View {
        GeometryReader { geometria in
            let tamanho = geometria.size
            let deitado = tamanho.width > tamanho.height
            let empilhados = tamanhoDoTexto.isAccessibilitySize && !deitado
            VStack(spacing: OmuIOSTema.Espaco.curto) {
                cabecalho
                switch estadoVisivel {
                case .parado:
                    telaParada(deitado: deitado)
                case .interrompido(let motivo):
                    gravacaoInterrompida(motivo, deitado: deitado)
                    controles(empilhados: empilhados)
                case .iniciando, .gravando, .pausado, .encerrando:
                    // O mesmo palco do toque em Gravar até a conversa guardada:
                    // a bola não some nem troca de lugar no caminho.
                    if deitado {
                        HStack(spacing: OmuIOSTema.Espaco.secao) {
                            mostrador(em: tamanho, deitado: true)
                                .frame(maxWidth: .infinity)
                            informacoes(linhas: 3)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        }
                    } else {
                        mostrador(em: tamanho, deitado: false)
                            .frame(maxHeight: .infinity)
                        informacoes(linhas: tamanho.height < 690 ? 3 : 4)
                            .layoutPriority(1)
                    }
                    controles(empilhados: empilhados)
                        .layoutPriority(2)
                        .opacity(andamento == nil ? 1 : 0)
                        .accessibilityHidden(andamento != nil)
                }
            }
            .animation(OmuIOSTema.Movimento.padrao, value: estadoVisivel)
            .frame(maxWidth: OmuIOSTema.Largura.leitura)
            .padding(.horizontal, OmuIOSTema.Espaco.pagina)
            .padding(.vertical, OmuIOSTema.Espaco.curto)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(OmuIOSTema.fundo.ignoresSafeArea())
        .simultaneousGesture(DragGesture(minimumDistance: 32).onEnded { gesto in
            if gesto.translation.height > 65,
               gesto.translation.height > abs(gesto.translation.width) * 1.5 {
                minimizar()
            }
        })
        .sheet(item: $folha) { painel in
            switch painel {
            case .escrever:
                NotaRapidaIOS(
                    titulo: "Nova nota", rascunho: $rascunho,
                    tempo: { gravador.tempoExato },
                    aoSalvar: { salvarRascunho(); folha = nil }
                )
                .presentationDetents([.medium, .large])
                .comAvisos(store.avisos)
            case .notas:
                NotasDaGravacaoIOS(gravador: gravador, avisos: store.avisos)
                    .comAvisos(store.avisos)
            }
        }
        .onChange(of: gravador.estado, initial: true) { anterior, atual in
            atualizarBloqueioDaTela()
            if anterior != atual { retomadaFalhou = false }
            switch atual {
            case .gravando:
                let anuncio = switch anterior {
                case .iniciando: "Gravação iniciada"
                case .gravando: "Gravação em andamento"
                default: "Gravação retomada"
                }
                anunciar(anuncio)
            case .pausado: anunciar("Gravação pausada")
            case .interrompido(let motivo): anunciar("Gravação interrompida. \(motivo.mensagemNaGravacao)")
            case .parado, .iniciando, .encerrando: break
            }
        }
        .onChange(of: fase) { _, atual in
            atualizarBloqueioDaTela()
            guard atual == .active, aguardandoAjustes else { return }
            aguardandoAjustes = false
            if gravador.falha == .semPermissao, AVAudioApplication.shared.recordPermission == .granted {
                iniciar()
            }
        }
        .onDisappear(perform: restaurarBloqueioDaTela)
        .accessibilityAction(.escape, minimizar)
        .accessibilityAction(.magicTap, alternarPausa)
    }

    private var cabecalho: some View {
        HStack(spacing: OmuIOSTema.Espaco.curto) {
            Button(action: minimizar) {
                Image(systemName: "chevron.down").frame(width: OmuIOSTema.alvoDeToque, height: OmuIOSTema.alvoDeToque)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .accessibilityLabel(gravador.emCurso ? "Ocultar, a gravação continua" : "Fechar")
            .accessibilityIdentifier("gravacao.minimizar")
            .disabled(!podeMinimizar)

            Spacer(minLength: 0)
            Label {
                Text(estadoVisivel.tituloNaGravacao)
                    .foregroundStyle(gravador.captando ? OmuIOSTema.texto : OmuIOSTema.textoSecundario)
            } icon: {
                Image(systemName: estadoVisivel.simboloNaGravacao)
                    .foregroundStyle(gravador.captando ? OmuIOSTema.gravar : OmuIOSTema.textoSecundario)
                    .accessibilityHidden(true)
            }
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)

            if gravador.emCurso, estadoVisivel != .encerrando {
                Menu {
                    Button("Descartar gravação", systemImage: "trash", role: .destructive) {
                        fecharAvisoDeMarca()
                        tempoAoFinalizar = gravador.tempoExato
                        executar {
                            salvarRascunho()
                            await store.descartarGravacao()
                            aoFechar()
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis").frame(width: OmuIOSTema.alvoDeToque, height: OmuIOSTema.alvoDeToque)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .accessibilityLabel("Mais opções da gravação")
                .accessibilityIdentifier("gravacao.opcoes")
                .disabled(!podeEditar)
            } else {
                Color.clear.frame(width: OmuIOSTema.alvoDeToque, height: OmuIOSTema.alvoDeToque)
            }
        }
    }

    private func mostrador(em tamanho: CGSize, deitado: Bool) -> some View {
        VStack(spacing: OmuIOSTema.Espaco.curto) {
            if !tamanhoDoTexto.isAccessibilitySize {
                let maximo = min(284, tamanho.width * 0.68, tamanho.height * (deitado ? 0.34 : 0.44))
                GeometryReader { area in
                    // O resto do espaço é das ondas que a voz faz em volta.
                    let diametro = min(area.size.width, area.size.height) * 0.68
                    OrbeDeVozIOSView(
                        medidor: gravador.medidor, diametro: diametro,
                        captando: gravador.captando && fase == .active && diametro > 0,
                        pausado: estadoVisivel == .pausado
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxHeight: maximo)
            }
            RelogioDaGravacao(gravador: gravador, tempoCongelado: tempoAoFinalizar)
        }
    }

    private func informacoes(linhas: Int) -> some View {
        textoENotas(linhas: linhas)
            .opacity(andamento == nil ? 1 : 0)
            .accessibilityHidden(andamento != nil)
            .overlay {
                if let andamento {
                    HStack(spacing: OmuIOSTema.Espaco.medio) {
                        ProgressView().tint(OmuIOSTema.destaqueEscuro)
                        Text(andamento)
                            .font(.headline)
                            .foregroundStyle(OmuIOSTema.texto)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
    }

    private func textoENotas(linhas: Int) -> some View {
        VStack(spacing: 0) {
            if gravador.semSom {
                Label("Sem som. Confira se o microfone está livre.", systemImage: "mic.slash")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(OmuIOSTema.textoSecundario)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, OmuIOSTema.Espaco.curto)
                    .padding(.horizontal, OmuIOSTema.Espaco.medio)
                    .background(OmuIOSTema.superficieSuave, in: RoundedRectangle(cornerRadius: OmuIOSTema.Raio.controle))
            } else if !tamanhoDoTexto.isAccessibilitySize {
                PreviaDaGravacao(gravador: gravador, linhas: linhas)
            }
            HStack(spacing: OmuIOSTema.Espaco.curto) {
                Button {
                    folha = .escrever
                } label: {
                    Label("Anotar", systemImage: "square.and.pencil")
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: OmuIOSTema.alvoDeToque)
                }
                .buttonStyle(.plain)
                .foregroundStyle(OmuIOSTema.destaqueEscuro)
                .accessibilityIdentifier("gravacao.anotar")
                Spacer(minLength: 0)
                if !gravador.notas.isEmpty {
                    resumoDasNotas
                }
            }
            .disabled(!podeEditar)
        }
        .foregroundStyle(OmuIOSTema.texto)
    }

    private var resumoDasNotas: some View {
        let quantidade = gravador.notas.count
        let contagem = quantidade == 1 ? "1 nota" : "\(quantidade) notas"
        let ultima = gravador.notas.last
        let resumo = ultima.map { $0.tipo == .marcador ? "marcador em \(FormatadorDeTempoIOS.relogio($0.start))" : $0.texto }
        return Button {
            folha = .notas
        } label: {
            HStack(spacing: OmuIOSTema.Espaco.minimo) {
                Text(tamanhoDoTexto.isAccessibilitySize ? contagem : resumo.map { "\(contagem) · última: \($0)" } ?? contagem)
                    .lineLimit(tamanhoDoTexto.isAccessibilitySize ? nil : 1)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .font(.footnote.weight(.medium))
            .frame(minHeight: OmuIOSTema.alvoDeToque)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(OmuIOSTema.textoSecundario)
        .accessibilityIdentifier("gravacao.notas")
        .accessibilityHint("Abre a lista de notas e marcadores")
    }

    private func controles(empilhados: Bool) -> some View {
        let disposicao = empilhados
            ? AnyLayout(VStackLayout(spacing: OmuIOSTema.Espaco.curto))
            : AnyLayout(HStackLayout(spacing: OmuIOSTema.Espaco.curto))
        return disposicao {
            if interrupcao == nil {
                controle(gravador.captando ? "Pausar" : "Retomar", simbolo: gravador.captando ? "pause.fill" : "play.fill",
                         rotulo: gravador.captando ? "Pausar gravação" : "Retomar gravação",
                         id: "gravacao.pausa", acao: alternarPausa)
            } else {
                controle("Anotar", simbolo: "square.and.pencil", rotulo: "Anotar",
                         id: "gravacao.anotar", acao: { folha = .escrever })
            }
            controle("Concluir", simbolo: "stop.fill", rotulo: "Concluir e salvar gravação",
                     id: "gravacao.concluir", principal: true, acao: concluir)
            controle("Marcar", simbolo: "bookmark", rotulo: "Marcar momento", id: "gravacao.marcar", acao: marcar)
        }
        .padding(.top, OmuIOSTema.Espaco.curto)
        .disabled(!podeEditar)
    }

    private func gravacaoInterrompida(_ motivo: CapturaIOS.Interrupcao, deitado: Bool) -> some View {
        let disposicao = deitado
            ? AnyLayout(HStackLayout(spacing: OmuIOSTema.Espaco.secao))
            : AnyLayout(VStackLayout(spacing: OmuIOSTema.Espaco.medio))
        return disposicao {
            RelogioDaGravacao(gravador: gravador)
                .frame(maxWidth: deitado ? 240 : .infinity)
            VStack(spacing: OmuIOSTema.Espaco.medio) {
                Text(retomadaFalhou ? "Ainda não foi possível continuar. \(motivo.mensagemNaGravacao)" : motivo.mensagemNaGravacao)
                    .font(.subheadline)
                    .foregroundStyle(OmuIOSTema.textoSecundario)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Continuar gravando", action: retomarAposInterrupcao)
                    .buttonStyle(.omuPrincipal)
                    .accessibilityIdentifier("gravacao.continuar")
                    .disabled(!podeEditar)
                if !gravador.notas.isEmpty { resumoDasNotas }
            }
            .frame(maxWidth: 420)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func telaParada(deitado: Bool) -> some View {
        Group {
            if let falha = gravador.falha {
                let disposicao = deitado
                    ? AnyLayout(HStackLayout(spacing: OmuIOSTema.Espaco.secao))
                    : AnyLayout(VStackLayout(spacing: OmuIOSTema.Espaco.largo))
                disposicao {
                    VStack(spacing: OmuIOSTema.Espaco.medio) {
                        if !tamanhoDoTexto.isAccessibilitySize {
                            Image(systemName: falha.simboloNaGravacao)
                                .font(.largeTitle)
                                .foregroundStyle(OmuIOSTema.perigo)
                                .accessibilityHidden(true)
                        }
                        Text(falha.tituloNaGravacao)
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(OmuIOSTema.texto)
                            .accessibilityAddTraits(.isHeader)
                    }
                    .frame(maxWidth: 380)
                    VStack(spacing: OmuIOSTema.Espaco.largo) {
                        // Deitado e com texto enorme, a explicação rola; o
                        // botão que resolve fica.
                        ViewThatFits(in: .vertical) {
                            Text(falha.mensagemNaGravacao)
                            ScrollView { Text(falha.mensagemNaGravacao) }
                        }
                        .font(.subheadline)
                        .foregroundStyle(OmuIOSTema.textoSecundario)
                        if falha == .semPermissao {
                            Button("Abrir Ajustes", action: abrirAjustes)
                                .buttonStyle(.omuPrincipal)
                        } else {
                            Button("Tentar de novo", action: iniciar)
                                .buttonStyle(.omuPrincipal)
                        }
                    }
                    .frame(maxWidth: 380)
                }
                .multilineTextAlignment(.center)
                .disabled(operacaoEmCurso)
            } else {
                Button("Gravar", action: iniciar)
                    .buttonStyle(.omuPrincipal)
                    .disabled(operacaoEmCurso)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func iniciar() {
        executar { await gravador.iniciar() }
    }

    private func abrirAjustes() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        aguardandoAjustes = true
        UIApplication.shared.open(url)
    }

    private func retomarAposInterrupcao() {
        guard interrupcao != nil, podeEditar else { return }
        executar {
            await gravador.retomar()
            if interrupcao != nil {
                retomadaFalhou = true
                anunciar("Ainda não foi possível continuar a gravação")
            }
        }
    }

    private func atualizarBloqueioDaTela() {
        guard fase == .active, gravador.captando else {
            restaurarBloqueioDaTela()
            return
        }
        guard valorAnteriorDoBloqueio == nil else { return }
        valorAnteriorDoBloqueio = UIApplication.shared.isIdleTimerDisabled
        UIApplication.shared.isIdleTimerDisabled = true
    }

    private func restaurarBloqueioDaTela() {
        guard let valorAnteriorDoBloqueio else { return }
        UIApplication.shared.isIdleTimerDisabled = valorAnteriorDoBloqueio
        self.valorAnteriorDoBloqueio = nil
    }

    private func controle(_ titulo: String, simbolo: String, rotulo: String, id: String,
                          principal: Bool = false, acao: @escaping () -> Void) -> some View {
        let grande = tamanhoDoTexto.isAccessibilitySize
        return Button(action: acao) {
            VStack(spacing: OmuIOSTema.Espaco.curto) {
                if !grande {
                    Image(systemName: simbolo)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(principal ? .white : OmuIOSTema.texto)
                        .frame(width: 56, height: 56)
                        .background(principal ? OmuIOSTema.gravar : OmuIOSTema.superficieSuave, in: Circle())
                }
                Text(titulo)
                    .font(.footnote.weight(principal ? .bold : .semibold))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(grande && principal ? .white : OmuIOSTema.texto)
            }
            .padding(.vertical, OmuIOSTema.Espaco.minimo)
            .frame(maxWidth: .infinity, minHeight: OmuIOSTema.alvoDeToque)
            .background(grande ? (principal ? OmuIOSTema.gravar : OmuIOSTema.superficieSuave) : .clear,
                        in: RoundedRectangle(cornerRadius: OmuIOSTema.Raio.controle))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(rotulo)
        .accessibilityIdentifier(id)
    }

    private func marcar() {
        guard podeEditar, let marca = gravador.marcarMomento() else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        store.avisos.mostrar(
            "Marcado em \(FormatadorDeTempoIOS.relogio(marca.start))",
            falado: "Marcado em \(FormatadorDeTempoIOS.falado(marca.start))", simbolo: Self.simboloDaMarca,
            acao: .init(titulo: "Desfazer") { [gravador] in gravador.removerNota(marca.id) }
        )
    }

    /// Daqui em diante, "Desfazer" não alcançaria mais a marca.
    private func fecharAvisoDeMarca() {
        store.avisos.retirar(simbolo: Self.simboloDaMarca)
    }

    private static let simboloDaMarca = "bookmark.fill"

    private func salvarRascunho() {
        if !rascunho.textoLimpo.isEmpty {
            gravador.anotar(rascunho.textoLimpo, em: rascunho.inicio ?? gravador.tempoExato)
        }
        rascunho = RascunhoDaNotaIOS()
    }

    private func executar(_ acao: @escaping @MainActor () async -> Void) {
        guard !operacaoEmCurso else { return }
        operacaoEmCurso = true
        Task {
            defer { operacaoEmCurso = false }
            await acao()
        }
    }

    private func alternarPausa() {
        if interrupcao != nil {
            retomarAposInterrupcao()
            return
        }
        guard podeEditar, gravador.estado == .gravando || gravador.estado == .pausado else { return }
        executar {
            if gravador.captando { await gravador.pausar() } else { await gravador.retomar() }
        }
    }

    private func concluir() {
        guard podeEditar else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        fecharAvisoDeMarca()
        tempoAoFinalizar = gravador.tempoExato
        executar {
            salvarRascunho()
            let id = await store.concluirGravacao()
            aoFechar()
            if let id {
                store.avisos.mostrar("Conversa guardada", tom: .sucesso, acao: .init(titulo: "Abrir") {
                    navegador.abrirConversa(id)
                })
            }
        }
    }

    private func minimizar() {
        guard podeMinimizar else { return }
        if gravador.estado == .iniciando {
            // Fechar antes de começar é desistir: a gravação não pode surgir
            // depois, com a tela já fechada.
            gravador.desistirDeAbrir()
        } else {
            salvarRascunho()
        }
        aoFechar()
    }
}

private enum FolhaDaGravacao: Identifiable {
    case escrever, notas
    var id: Self { self }
}

private struct RelogioDaGravacao: View {
    let gravador: GravadorIOS
    var tempoCongelado: TimeInterval? = nil
    @ScaledMetric(relativeTo: .largeTitle) private var tamanho: CGFloat = 62

    var body: some View {
        let tempo = tempoCongelado ?? TimeInterval(gravador.segundos)
        Text(FormatadorDeTempoIOS.relogio(tempo))
            .font(.system(size: min(96, tamanho), weight: .semibold, design: .rounded).monospacedDigit())
            .foregroundStyle(OmuIOSTema.texto)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .accessibilityLabel("Tempo de gravação")
            .accessibilityValue(FormatadorDeTempoIOS.falado(tempo))
            .accessibilityAddTraits(.updatesFrequently)
            .layoutPriority(1)
    }
}

private struct PreviaDaGravacao: View {
    let gravador: GravadorIOS
    let linhas: Int
    @ScaledMetric(relativeTo: .callout) private var alturaDaLinha: CGFloat = 21
    @Environment(\.accessibilityReduceMotion) private var reduzirMovimento
    @State private var posicao = ScrollPosition(edge: .bottom)

    var body: some View {
        let palavras = gravador.previa.split(whereSeparator: \.isWhitespace)
        // A altura é a mesma com e sem texto: a bola não pode pular quando a
        // primeira palavra chega.
        Group {
            if palavras.isEmpty {
                Text("A transcrição é feita no iPhone após concluir.")
                    .font(.footnote)
                    .foregroundStyle(OmuIOSTema.textoSecundario)
            } else {
                ScrollView {
                    Text(palavras.suffix(80).joined(separator: " "))
                        .font(.callout)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .defaultScrollAnchor(.bottom, for: .alignment)
                .defaultScrollAnchor(.bottom, for: .initialOffset)
                .scrollIndicators(.hidden)
                .scrollDisabled(true)
                .scrollPosition($posicao)
                .onScrollGeometryChange(for: CGFloat.self) { $0.contentSize.height } action: { _, _ in
                    withAnimation(reduzirMovimento ? nil : OmuIOSTema.Movimento.rapido) {
                        posicao.scrollTo(edge: .bottom)
                    }
                }
                .mask {
                    VStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                            .frame(height: alturaDaLinha * 0.75)
                        Rectangle()
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Transcrição ao vivo")
                .accessibilityValue(palavras.suffix(40).joined(separator: " "))
            }
        }
        .frame(maxWidth: .infinity, alignment: .bottomLeading)
        .frame(height: alturaDaLinha * CGFloat(linhas), alignment: .bottomLeading)
    }
}

@MainActor
private func anunciar(_ texto: String) {
    AccessibilityNotification.Announcement(texto).post()
}
