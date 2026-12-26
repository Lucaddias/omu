import Foundation
import Observation
import OSLog
import WatchKit

@MainActor
@Observable
final class RelogioStore {
    private static let logger = Logger(subsystem: "com.papagaio.Papagaio", category: "fila-do-relogio")

    let gravador: GravadorDoRelogio
    let medidor = MedidorDeVoz()
    private(set) var recentes: [ArquivoDoRelogio] = []
    private(set) var aviso: String?
    private(set) var iPhonePorPerto = true
    @ObservationIgnored private let arquivos: ArquivosDoRelogio
    @ObservationIgnored private let fila: FilaDeAudioDoRelogio
    @ObservationIgnored private let correio: CorreioDoRelogio
    @ObservationIgnored private let transporte: (any TransporteDoRelogio)?
    @ObservationIgnored private var tentativas: [UUID: ContinuousClock.Instant] = [:]
    @ObservationIgnored private var ultimaConsulta: ContinuousClock.Instant?
    @ObservationIgnored private var reagendamento: Task<Void, Never>?
    @ObservationIgnored private var disponivelAntes = false
    @ObservationIgnored private var iniciou = false

    init(argumentos: [String] = ProcessInfo.processInfo.arguments) {
        let suporte = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let raiz: URL
        #if DEBUG
        if argumentos.contains("-OmuTesteRelogio") || argumentos.contains("-OmuGravadorSimulado") {
            raiz = suporte.appending(path: "RelogioTeste", directoryHint: .isDirectory)
            if argumentos.contains("-OmuLimparRelogioTeste") {
                try? FileManager.default.removeItem(at: raiz)
            }
        } else {
            raiz = suporte.appending(path: "Relogio", directoryHint: .isDirectory)
        }
        #else
        raiz = suporte.appending(path: "Relogio", directoryHint: .isDirectory)
        #endif
        arquivos = ArquivosDoRelogio(raiz: raiz.appending(path: "Gravacoes"))
        #if DEBUG
        if argumentos.contains("-OmuSementeDoRelogio") { SementesDoRelogio.plantar(em: arquivos) }
        #endif
        fila = FilaDeAudioDoRelogio(arquivos: arquivos)
        let correio = CorreioDoRelogio(raiz: raiz.appending(path: "Correio"))
        self.correio = correio
        #if DEBUG
        if argumentos.contains("-OmuSemTransporteRelogio") {
            transporte = nil
        } else {
            transporte = TransporteWatchConnectivity(raiz: raiz, receberMensagem: correio.receber)
        }
        #else
        transporte = TransporteWatchConnectivity(raiz: raiz, receberMensagem: correio.receber)
        #endif
        gravador = GravadorDoRelogio(arquivos: arquivos, argumentos: argumentos)
        gravador.aoMudar = { [weak self] in self?.sincronizar() }
        gravador.aoMedir = { [weak self] nivel in
            guard let self else { return }
            if nivel == 0 { self.medidor.zerar() } else { self.medidor.registrar(nivel) }
        }
        transporte?.aoMudar = { [weak self] in self?.aoMudarTransporte() }
        transporte?.aoChegar = { [weak self] in self?.sincronizar() }
        transporte?.aoFalharAudio = { [weak self] id in self?.aoFalharAudio(id) }
        recarregar()
    }

    isolated deinit {
        reagendamento?.cancel()
    }

    func iniciar() async {
        guard !iniciou else { return }
        iniciou = true
        transporte?.ativar()
        disponivelAntes = transporte?.disponivel == true
        await gravador.recuperar()
        sincronizar(consultar: true)
        #if DEBUG
        await gravarSozinho()
        #endif
    }

    #if DEBUG
    /// `-OmuGravarSozinho 6`: grava seis segundos e conclui, para a prova entre os dois simuladores não depender de
    /// toque nenhum.
    private func gravarSozinho() async {
        let argumentos = ProcessInfo.processInfo.arguments
        guard let indice = argumentos.firstIndex(of: "-OmuGravarSozinho"), indice + 1 < argumentos.count,
              let segundos = Double(argumentos[indice + 1])
        else { return }
        await gravador.iniciar()
        if argumentos.contains("-OmuPausar") {
            try? await Task.sleep(for: .seconds(2))
            return gravador.pausar()
        }
        try? await Task.sleep(for: .seconds(segundos / 2))
        gravador.marcar()
        try? await Task.sleep(for: .seconds(segundos / 2))
        await gravador.concluir()
    }
    #endif

    #if DEBUG
    /// `-OmuAbrirRecente 2`: já entra na terceira conversa da lista.
    var abertaNoComeco: [UUID] {
        let argumentos = ProcessInfo.processInfo.arguments
        guard let indice = argumentos.firstIndex(of: "-OmuAbrirRecente"), indice + 1 < argumentos.count,
              let qual = Int(argumentos[indice + 1]), recentes.indices.contains(qual)
        else { return [] }
        return [recentes[qual].id]
    }
    #endif

    /// O que já está na fila do sistema também só espera, enquanto o iPhone não estiver por perto.
    func situacao(de arquivo: ArquivoDoRelogio) -> SituacaoDoRelogio {
        arquivo.situacao.exibida(iPhonePorPerto: iPhonePorPerto)
    }

    var temEntregasPendentes: Bool {
        (transporte as? TransporteWatchConnectivity)?.temEntregasPendentes == true
    }

    func sincronizar(consultar: Bool = false) {
        aviso = nil
        let perto = transporte?.aoAlcance ?? true
        if iPhonePorPerto != perto { iPhonePorPerto = perto }
        for mensagem in correio.retirar() {
            guard case let .atualizar(atualizacao) = mensagem else { continue }
            let antes = arquivos.ler(atualizacao.id)?.situacao
            do { try fila.receber(atualizacao) } catch {
                Self.logger.error("resposta do iPhone não guardada: \(error.localizedDescription, privacy: .public)")
            }
            guard let agora = arquivos.ler(atualizacao.id)?.situacao, agora != antes else { continue }
            if case .falhou = agora { WKInterfaceDevice.current().play(.failure) }
            if agora == .pronta { WKInterfaceDevice.current().play(.notification) }
        }
        fila.limparRecentes()
        enviarPendentes()
        recarregar()
        if consultar { consultarIPhone() }
    }

    func tentarDeNovo(_ id: UUID) {
        guard var arquivo = arquivos.ler(id), !arquivo.confirmadaNoIPhone else { return }
        if case .falhou = arquivo.situacao {
            arquivo.situacao = .esperandoIPhone
            try? arquivos.guardar(arquivo)
        }
        tentativas[id] = nil
        Task {
            // Sem espaço para converter, o que ficou foram as partes: é daí que se recomeça.
            await gravador.recuperar()
            sincronizar(consultar: true)
        }
    }

    func apagar(_ id: UUID) {
        do {
            transporte?.cancelarAudio(id)
            try arquivos.apagar(id)
            recarregar()
        } catch {
            aviso = "Não foi possível apagar. Tente de novo."
            WKInterfaceDevice.current().play(.failure)
        }
    }

    private func aoMudarTransporte() {
        let agora = transporte?.disponivel == true
        if agora && !disponivelAntes {
            tentativas.removeAll()
            ultimaConsulta = nil
        }
        disponivelAntes = agora
        sincronizar(consultar: true)
    }

    private func aoFalharAudio(_ id: UUID) {
        guard var arquivo = arquivos.ler(id), !arquivo.confirmadaNoIPhone else { return }
        if arquivo.situacao == .enviando {
            arquivo.situacao = .esperandoIPhone
            try? arquivos.guardar(arquivo)
            recarregar()
        }
        agendarNovaTentativa()
    }

    private func recarregar() {
        let lista = arquivos.listar().filter { $0.situacao != .gravando }
        tentativas = tentativas.filter { id, _ in lista.contains { $0.id == id && !$0.confirmadaNoIPhone } }
        if recentes != lista { recentes = lista }
    }

    private func enviarPendentes() {
        guard let transporte else { return }
        let pendentes = fila.pendentes(semDuplicar: transporte.audiosNaFila)
        var precisaReagendar = false
        for var arquivo in pendentes.reversed() {
            guard transporte.disponivel else {
                if arquivo.situacao == .enviando {
                    arquivo.situacao = .esperandoIPhone
                    try? arquivos.guardar(arquivo)
                }
                continue
            }
            if let instante = tentativas[arquivo.id], instante.duration(to: .now) < .seconds(15) {
                precisaReagendar = true
                continue
            }
            tentativas[arquivo.id] = .now
            do {
                try transporte.enviar(arquivos.audio(arquivo.gravacao), gravacao: arquivo.gravacao)
                arquivo.situacao = .enviando
                try arquivos.guardar(arquivo)
                precisaReagendar = true
            } catch {
                Self.logger.notice("Áudio ficou na fila: \(error.localizedDescription)")
                precisaReagendar = true
            }
        }
        if precisaReagendar { agendarNovaTentativa() }
    }

    private func agendarNovaTentativa() {
        guard reagendamento == nil else { return }
        reagendamento = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(16))
            guard let self else { return }
            self.reagendamento = nil
            if !Task.isCancelled { self.sincronizar(consultar: true) }
        }
    }

    private func consultarIPhone() {
        guard let transporte, transporte.disponivel, !recentes.isEmpty else { return }
        if let previa = ultimaConsulta, previa.duration(to: .now) < .seconds(10) { return }
        ultimaConsulta = .now
        let ids = recentes.map(\.id)
        if !ids.isEmpty { try? transporte.enviar(.consultar(ids), envio: UUID()) }
    }
}
