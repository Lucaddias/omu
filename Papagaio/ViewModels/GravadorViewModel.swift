import AppKit
import AVFoundation
import Foundation
import Speech
import Observation
import PapagaioCore

/// Estado de gravação para a UI. Fica no app, não em `PapagaioCore` — a
/// biblioteca não conhece SwiftUI nem `@Observable` de tela.
@MainActor
@Observable
final class GravadorViewModel {
    enum Estado: Equatable {
        case ocioso
        case gravando
        case pausado
        case processando
        case falhou(String)
    }

    private(set) var estado: Estado = .ocioso {
        didSet {
            if oldValue != estado { aoMudarEstado?(estado) }
        }
    }
    /// O que a última gravação ou importação tem a dizer. Quem mostra, e por quanto tempo, é a janela.
    private(set) var avisos: [String] = []
    func esquecerAvisos() { avisos = [] }

    /// Na importação, use a data original e deixe usavaFones desconhecido. Na gravação, a data é
    /// implícita e os fones observados decidem o cancelamento de eco.
    var aoProduzirAudio: (@MainActor (_ titulo: String, _ pastaRelativa: String,
                                      _ duracao: TimeInterval,
                                      _ notas: [NotaDaConversa],
                                      _ dataDeGravacao: Date?,
                                      _ usavaFones: Bool?) async -> Void)?

    /// Limpa o contexto de destino da gravação em qualquer superfície da UI.
    var aoCancelarGravacao: (@MainActor () -> Void)?

    /// Chamado quando a gravação encerra sem gerar arquivo (duração 0).
    var aoEncerrarSemAudio: (@MainActor () -> Void)?

    /// Avisa quem vive além da janela (como o painel flutuante) quando o estado muda.
    var aoMudarEstado: (@MainActor (Estado) -> Void)?

    /// Pergunta antes de descartar.
    var confirmarCancelamento: @MainActor () -> Bool = GravadorViewModel.alertaDeCancelamento

    /// Importações em andamento.
    private(set) var importacoesEmCurso = 0
    var importando: Bool { importacoesEmCurso > 0 }
    private(set) var iniciando = false
    var finalizando: Bool { estado == .processando || !pastasEmEntrega.isEmpty }

    private(set) var previaDoMicrofone = ""
    /// Quem anima com a voz lê daqui: cada medidor redesenha só quem o observa.
    @ObservationIgnored let medidorDaConversa = MedidorDeVoz()
    @ObservationIgnored let medidorDoMicrofone = MedidorDeVoz()
    @ObservationIgnored let medidorDoSistema = MedidorDeVoz()

    /// O valor vem da quantidade de amostras que já entrou na mixagem, não do relógio do sistema. Assim o
    /// carimbo de uma nota aponta para o mesmo instante que será reproduzido depois.
    /// O instante exato, para prender uma nota ao áudio. Anda vinte vezes por segundo, e por isso não é observado.
    @ObservationIgnored private(set) var tempoDeGravacao: TimeInterval = 0 {
        didSet { if segundos != Int(tempoDeGravacao) { segundos = Int(tempoDeGravacao) } }
    }
    /// O que as telas mostram.
    private(set) var segundos = 0
    private(set) var notasDaGravacao: [NotaDaConversa] = []
    var rascunhoDaNota = ""
    var proximaNotaSeraCritica = false

    private var sessao: (any SessaoDeGravacaoDoMac)?
    /// Trocável para gravar sem microfone, nos testes e na demonstração.
    @ObservationIgnored var criarSessao: @MainActor (Armazenamento) -> any SessaoDeGravacaoDoMac = {
        SessaoGravacao(armazenamento: $0)
    }
    private var tarefaNivel: Task<Void, Never>?
    private var identificadorDaGravacao: UUID?
    private let armazenamento: Armazenamento?
    /// Pastas de gravações já encerradas cuja conversa ainda está sendo registrada pela biblioteca.
    private var pastasEmEntrega: Set<String> = []
    @ObservationIgnored private var tarefaDeFinalizacao: Task<Void, Never>?

    /// A recuperação ignora gravações em curso e entregas pendentes. Retorne nil durante a cópia da
    /// importação porque a pasta ainda é desconhecida.
    var pastasEmUso: Set<String>? {
        guard !importando else { return nil }
        var pastas = pastasEmEntrega
        if let sessao {
            pastas.insert(Armazenamento.caminhoRelativo(id: sessao.id))
        }
        return pastas
    }

    /// Finaliza a gravação em curso (se houver) e espera a conversa ser registrada. É o que o encerramento
    /// do app chama antes de sair: sem isso, ⌘Q no meio de uma reunião deixava o áudio sem registro.
    func finalizarAntesDeEncerrar() async {
        if let emCurso = tarefaDeFinalizacao {
            await emCurso.value
        } else if gravando {
            await parar()
        }
    }

    /// Os testes injetam armazenamento e estado inicial para simular gravação ou pausa sem microfone.
    init(armazenamento: Armazenamento? = nil, estadoInicial: Estado = .ocioso) {
        self.armazenamento = armazenamento ?? (try? Armazenamento.padrao())
        estado = estadoInicial
        if self.armazenamento == nil {
            estado = .falhou("não foi possível abrir a pasta de suporte do app".localized)
        }
    }

    var gravando: Bool { estado == .gravando || estado == .pausado }
    var pausado: Bool { estado == .pausado }

    // MARK: - Gravação

    func alternarGravacao() async {
        if gravando {
            await parar()
        } else if !finalizando, !iniciando, !importando {
            await iniciar()
        }
    }

    func pausar() async {
        guard estado == .gravando, let sessao else { return }
        tempoDeGravacao = sessao.tempoDecorrido
        await sessao.pausar()
        tarefaNivel?.cancel()
        tarefaNivel = nil
        estado = .pausado
    }

    func continuar() async {
        guard estado == .pausado, let sessao else { return }
        await sessao.continuar()
        estado = .gravando
        iniciarMonitoramentoDeNivel(sessao: sessao, identificador: identificadorDaGravacao ?? UUID())
    }

    /// Cancelar apaga áudio e notas da gravação em curso, sem lixeira.
    func cancelarComConfirmacao() async {
        guard gravando else { return }
        guard confirmarCancelamento() else { return }
        await cancelar()
    }

    private static func alertaDeCancelamento() -> Bool {
        let alerta = NSAlert()
        alerta.alertStyle = .warning
        alerta.messageText = "Cancelar a gravação?".localized
        alerta.informativeText = "O áudio capturado até agora é descartado.".localized
        let descartar = alerta.addButton(withTitle: "Cancelar gravação".localized)
        descartar.hasDestructiveAction = true
        alerta.addButton(withTitle: "Continuar gravando".localized)
        NSApp.activate(ignoringOtherApps: true)
        return alerta.runModal() == .alertFirstButtonReturn
    }

    func cancelar() async {
        aoCancelarGravacao?()
        tarefaNivel?.cancel()
        tarefaNivel = nil
        guard let sessao else {
            limparDepoisDeGravar()
            estado = .ocioso
            return
        }
        await sessao.descartar()
        self.sessao = nil
        previaDoMicrofone = ""
        identificadorDaGravacao = nil
        avisos = ["Gravação cancelada — nenhum arquivo foi criado.".localized]
        tempoDeGravacao = 0
        limparDepoisDeGravar()
        estado = .ocioso
    }

    private func iniciar() async {
        guard !iniciando, !gravando, estado != .processando, !importando, let armazenamento else { return }
        iniciando = true
        defer { iniciando = false }

        // Descarta qualquer sessão que tenha sobrado. A tentativa seguinte então falhava com "recusou
        // começar a gravar" sem motivo aparente.
        if let anterior = sessao {
            await anterior.descartar()
            sessao = nil
        }
        tarefaNivel?.cancel()
        tarefaNivel = nil

        avisos = []
        tempoDeGravacao = 0
        notasDaGravacao = []
        rascunhoDaNota = ""
        proximaNotaSeraCritica = false

        previaDoMicrofone = ""
        let sessao = criarSessao(armazenamento)
        sessao.idiomaDaPrevia = LocalizacaoDoApp.localeAtual
        sessao.aoTranscreverAoVivo = { [weak self] texto in
            self?.previaDoMicrofone = String(texto.suffix(220))
        }
        do {
            try await sessao.iniciar()
        } catch {
            // Sem isto a sessão que falhou continuava sendo a `self.sessao` de uma tentativa anterior, e
            // nada a soltava.
            self.sessao = nil
            previaDoMicrofone = ""
            estado = .falhou(error.localizedDescription)
            return
        }

        self.sessao = sessao
        estado = .gravando
        let identificador = UUID()
        identificadorDaGravacao = identificador

        // O medidor é atômico: ler o nível daqui, a ~20 Hz, não toca na thread de áudio.
        iniciarMonitoramentoDeNivel(sessao: sessao, identificador: identificador)
    }

    func parar() async {
        if let emCurso = tarefaDeFinalizacao {
            await emCurso.value
            return
        }
        guard gravando, let sessao else { return }
        tarefaNivel?.cancel()
        tarefaNivel = nil

        // A última atualização visual acontece a cada 50 ms.
        tempoDeGravacao = sessao.tempoDecorrido
        confirmarRascunhoDaNota()

        estado = .processando
        self.sessao = nil
        previaDoMicrofone = ""
        identificadorDaGravacao = nil
        // Retire as notas antes do primeiro await para que a finalização não apague notas de uma
        // gravação nova.
        let notasDestaGravacao = notasDaGravacao
        limparDepoisDeGravar()

        let tarefa = Task { @MainActor in
            defer {
                if self.estado == .processando { self.estado = .ocioso }
                self.tarefaDeFinalizacao = nil
            }
            let resultado = await sessao.parar()
            self.avisos = resultado.avisos
            self.tempoDeGravacao = resultado.duracao

            // Gravação descartada por ser curta demais volta com duração 0 e já foi apagada do disco —
            // não entra na biblioteca.
            if resultado.duracao > 0 {
                let notas = notasDestaGravacao.map { nota in
                    var notaAjustada = nota
                    notaAjustada.start = min(max(0, nota.start), resultado.duracao)
                    return notaAjustada
                }
                self.pastasEmEntrega.insert(resultado.pastaRelativa)
                defer { self.pastasEmEntrega.remove(resultado.pastaRelativa) }
                await self.aoProduzirAudio?(
                    Self.tituloParaAgora(),
                    resultado.pastaRelativa,
                    resultado.duracao,
                    Self.notasParaArquivo(notas),
                    nil,
                    resultado.usavaFones
                )
            } else {
                self.aoEncerrarSemAudio?()
                if !notasDestaGravacao.isEmpty {
                    // Uma gravação curta é descartada junto com o áudio, portanto não há um arquivo ao qual as
                    // notas possam pertencer.
                    self.avisos.append(
                        "As notas também foram descartadas porque a gravação era curta demais para criar um arquivo.".localized
                    )
                }
            }
        }
        tarefaDeFinalizacao = tarefa
        await tarefa.value
    }

    /// O sistema encerrou o gravador sozinho (entrada removida, disco cheio).
    private func finalizarPorInterrupcao(_ identificador: UUID) async {
        guard identificadorDaGravacao == identificador, gravando else { return }
        await parar()
    }

    private func iniciarMonitoramentoDeNivel(sessao: any SessaoDeGravacaoDoMac, identificador: UUID) {
        identificadorDaGravacao = identificador
        tarefaNivel = Task { [weak self] in
            while !Task.isCancelled {
                let valor = sessao.nivelNoMicrofone
                let valorSistema = sessao.nivelNoSistema
                let tempo = sessao.tempoDecorrido
                let interrompida = sessao.interrompida
                await MainActor.run {
                    guard self?.identificadorDaGravacao == identificador,
                          self?.estado == .gravando
                    else { return }
                    self?.medidorDoMicrofone.registrar(valor)
                    self?.medidorDoSistema.registrar(valorSistema)
                    self?.medidorDaConversa.registrar(max(valor, valorSistema))
                    self?.tempoDeGravacao = tempo
                }
                if interrompida {
                    // Tarefa nova: `parar()` cancela esta, e o registro na biblioteca não pode herdar o
                    // cancelamento.
                    Task { @MainActor [weak self] in
                        await self?.finalizarPorInterrupcao(identificador)
                    }
                    return
                }
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
    }

    private func limparDepoisDeGravar() {
        [medidorDaConversa, medidorDoMicrofone, medidorDoSistema].forEach { $0.zerar() }
        notasDaGravacao = []
        rascunhoDaNota = ""
        proximaNotaSeraCritica = false
    }

    /// Título provisório de uma gravação. O resumo produz um título melhor (`Resumo.titulo`) — mas só
    /// depois de rodar, e a lista precisa mostrar alguma coisa enquanto isso.
    private static func tituloParaAgora() -> String {
        let formato = Date.FormatStyle(date: .abbreviated, time: .shortened)
        return "Gravação de %@".localized(Date().formatted(formato))
    }

    /// Preserve uma nota por anotação e seu instante para navegar pelo áudio, editar ou excluir cada
    /// registro individualmente.
    private static func notasParaArquivo(_ notas: [NotaDaConversa]) -> [NotaDaConversa] {
        notas.sorted {
            $0.start == $1.start ? $0.id.uuidString < $1.id.uuidString : $0.start < $1.start
        }
    }

    // MARK: - Notas da gravação

    /// Registra o texto atual com o carimbo de tempo do áudio. Vale também com a gravação pausada — é
    /// justamente quando sobra tempo para anotar. O instante é `tempoDeGravacao`, congelado na pausa.
    func adicionarNota() {
        let texto = rascunhoDaNota.trimmingCharacters(in: .whitespacesAndNewlines)
        guard gravando, !texto.isEmpty else { return }

        notasDaGravacao.append(
            NotaDaConversa(
                texto: texto,
                start: tempoDeGravacao,
                critica: proximaNotaSeraCritica,
                tipo: .nota
            )
        )
        rascunhoDaNota = ""
        proximaNotaSeraCritica = false
    }

    /// Permita corrigir a nota sem aguardar processamento. Texto vazio preserva o instante como marcador.
    func editarNota(_ nota: NotaDaConversa, texto: String) {
        guard let indice = notasDaGravacao.firstIndex(where: { $0.id == nota.id }) else { return }
        let limpo = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        notasDaGravacao[indice].texto = limpo
        notasDaGravacao[indice].tipo = limpo.isEmpty ? .marcador : .nota
    }

    /// Existe porque anotar ao vivo erra: a pessoa aperta Enter sem querer, ou registra algo que percebe em
    /// seguida ser irrelevante. Sem isso, o engano só sairia depois de a transcrição terminar.
    func removerNota(_ nota: NotaDaConversa) {
        notasDaGravacao.removeAll { $0.id == nota.id }
    }

    /// Um marcador é uma nota sem texto livre que conserva o instante exato da
    /// conversa. Pode ser usado depois para localizar um ponto relevante.
    func inserirMarcador() {
        guard gravando else { return }

        notasDaGravacao.append(
            NotaDaConversa(
                texto: "",
                start: tempoDeGravacao,
                critica: proximaNotaSeraCritica,
                tipo: .marcador
            )
        )
        proximaNotaSeraCritica = false
    }

    private func confirmarRascunhoDaNota() {
        adicionarNota()
    }

    // MARK: - Importação

    /// - Important: `url` precisa vir do `.fileImporter` com o acesso security-scoped já aberto por quem
    /// chama.
    func importar(_ url: URL) async {
        guard let armazenamento else { return }
        // Com uma gravação em curso, importar mexia no estado dela: o selo
        // "Gravando" sumia e a próxima gravação descartava a que seguia viva.
        guard !gravando, !iniciando, estado != .processando else {
            avisos.append("Finalize a gravação em andamento antes de importar um áudio.".localized)
            return
        }
        importacoesEmCurso += 1
        defer { importacoesEmCurso -= 1 }
        if case .falhou = estado { estado = .ocioso }
#if OMU_PERF
        let inicioImportacao = DispatchTime.now().uptimeNanoseconds
        PerfProbe.shared.registrarImportacaoInicio(url)
#endif
        do {
            let importado = try await ImportadorAudio(armazenamento: armazenamento).importar(de: url)
            avisos = ["Áudio importado".localized]
            await aoProduzirAudio?(
                importado.tituloSugerido, importado.pastaRelativa, importado.duracao, [],
                importado.dataOriginal,
                nil
            )
#if OMU_PERF
            let duracao = Double(DispatchTime.now().uptimeNanoseconds &- inicioImportacao) / 1_000_000_000
            PerfProbe.shared.registrarImportacaoFim(
                duracao: duracao,
                bytes: importado.bytes,
                duracaoAudio: importado.duracao
            )
#endif
        } catch {
            let mensagem = Self.mensagemAmigavelDeImportacao(error)
            // Uma gravação pode ter começado enquanto a cópia rodava; a falha da importação não pode
            // derrubar o estado dela.
            if gravando {
                avisos.append(mensagem)
            } else {
                estado = .falhou(mensagem)
            }
#if OMU_PERF
            let duracao = Double(DispatchTime.now().uptimeNanoseconds &- inicioImportacao) / 1_000_000_000
            PerfProbe.shared.registrarImportacaoFim(
                duracao: duracao,
                bytes: 0,
                erro: String(describing: error)
            )
#endif
        }
    }

    private static func mensagemAmigavelDeImportacao(_ error: Error) -> String {
        let nsError = error as NSError
        let texto = "\(nsError.localizedDescription) \(nsError.localizedFailureReason ?? "")"
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)

        if texto.contains("iphone") || texto.contains("locked") || texto.contains("bloqueado") {
            return "Você precisa desbloquear seu iPhone antes de importar esse áudio.".localized
        }
        if nsError.domain == NSCocoaErrorDomain && [257, 260, 513].contains(nsError.code) {
            return "Não consegui acessar esse áudio. Se ele estiver no iPhone, desbloqueie o aparelho e tente importar de novo.".localized
        }
        return error.localizedDescription
    }
}

/// installTap chama na thread de áudio em tempo real; acessar MainActor ali aborta pelo libdispatch.
/// Mantenha arquivo e pedido Speech fora desse isolamento e entregue o texto por callback para o consumidor
/// trocar de ator.
final class CapturaDeDitado: @unchecked Sendable {
    let arquivoDeAudio: URL

    private let motor = AVAudioEngine()
    private let pedido = SFSpeechAudioBufferRecognitionRequest()
    private var tarefa: SFSpeechRecognitionTask?
    private var saida: AVAudioFile?

    init(arquivoDeAudio: URL) {
        self.arquivoDeAudio = arquivoDeAudio
    }

    /// Nesse caso só o arquivo é gravado e o Whisper transcreve no fim — sem parciais, mas também sem
    /// enviar áudio a servidor nenhum, que é o que a descrição de uso promete.
    func iniciar(
        reconhecedor: SFSpeechRecognizer?,
        aoReconhecer: @escaping @Sendable (String) -> Void
    ) throws {
        let entrada = motor.inputNode
        let formato = entrada.outputFormat(forBus: 0)

        // Sem microfone o formato vem com 0 Hz, e o `installTap` com formato inválido aborta o processo em
        // vez de lançar erro.
        guard formato.sampleRate > 0, formato.channelCount > 0 else {
            throw ErroDeDitado.semEntradaDeAudio
        }

        let arquivo = try AVAudioFile(forWriting: arquivoDeAudio, settings: formato.settings)
        saida = arquivo

        // Só no dispositivo: sem essa exigência o `SFSpeechRecognizer` manda o áudio para os servidores da
        // Apple quando o Mac não tem o modelo local do idioma.
        let pedidoDoTap: SFSpeechAudioBufferRecognitionRequest?
        if let reconhecedor, reconhecedor.supportsOnDeviceRecognition {
            pedido.shouldReportPartialResults = true
            pedido.requiresOnDeviceRecognition = true
            tarefa = reconhecedor.recognitionTask(with: pedido) { resultado, _ in
                guard let texto = resultado?.bestTranscription.formattedString else { return }
                aoReconhecer(texto)
            }
            pedidoDoTap = pedido
        } else {
            pedidoDoTap = nil
        }

        entrada.installTap(onBus: 0, bufferSize: 2_048, format: formato) { buffer, _ in
            pedidoDoTap?.append(buffer)
            try? arquivo.write(from: buffer)
        }

        motor.prepare()
        try motor.start()
    }

    func encerrar() {
        if motor.isRunning { motor.stop() }
        motor.inputNode.removeTap(onBus: 0)
        pedido.endAudio()
        tarefa?.cancel()
        tarefa = nil
        saida = nil
    }

    enum ErroDeDitado: LocalizedError {
        case semEntradaDeAudio
        case reconhecimentoIndisponivel

        var errorDescription: String? {
            switch self {
            case .semEntradaDeAudio: "Nenhum microfone disponível.".localized
            case .reconhecimentoIndisponivel: "O reconhecimento de fala não está disponível agora.".localized
            }
        }
    }
}

/// Speech fornece parciais em tempo real. Whisper usa o arquivo completo para refinar o texto; preserve as
/// parciais se ele falhar.
@MainActor
@Observable
final class DitadoDeNota {
    enum Estado: Equatable {
        case ocioso
        case gravando
        case transcrevendo
        case falhou(String)
    }

    private(set) var estado: Estado = .ocioso
    private(set) var textoParcial = ""
    private(set) var iniciando = false

    var gravando: Bool { estado == .gravando }
    var ocupado: Bool { estado == .gravando || estado == .transcrevendo || iniciando }

    @ObservationIgnored private var captura: CapturaDeDitado?
    @ObservationIgnored private var geracaoDeInicio = 0
    @ObservationIgnored var pedirMicrofone: (@MainActor () async -> Bool)?
    @ObservationIgnored var pedirFala: (@MainActor () async -> Bool)?

    func iniciar() async {
        guard !iniciando, !ocupado else { return }
        iniciando = true
        geracaoDeInicio += 1
        let geracao = geracaoDeInicio
        defer { iniciando = false }
        estado = .ocioso
        textoParcial = ""

        // Microfone primeiro: tocar no `inputNode` antes da permissão devolve
        // formato inválido, e formato inválido no tap aborta o processo.
        let micAutorizado = if let pedirMicrofone { await pedirMicrofone() } else { await autorizarMicrofone() }
        guard micAutorizado else {
            guard !Task.isCancelled, geracao == geracaoDeInicio else { return }
            estado = .falhou("Autorize o microfone em Ajustes do Sistema › Privacidade › Microfone.".localized)
            return
        }
        guard !Task.isCancelled, geracao == geracaoDeInicio else { return }
        let falaAutorizada = if let pedirFala { await pedirFala() } else { await autorizarFala() }
        guard falaAutorizada else {
            guard !Task.isCancelled, geracao == geracaoDeInicio else { return }
            estado = .falhou("Autorize o reconhecimento de fala em Ajustes do Sistema › Privacidade.".localized)
            return
        }
        guard !Task.isCancelled, geracao == geracaoDeInicio else { return }

        // Os parciais seguem o idioma do app. Sem reconhecimento local nesse idioma o ditado continua — o
        // Whisper transcreve no fim —, só não mostra texto enquanto a pessoa fala.
        let reconhecedor = Self.reconhecedorLocal()

        let destino = FileManager.default.temporaryDirectory
            .appendingPathComponent("ditado-\(UUID().uuidString).caf")
        let nova = CapturaDeDitado(arquivoDeAudio: destino)

        do {
            try nova.iniciar(reconhecedor: reconhecedor) { [weak self] texto in
                Task { @MainActor [weak self] in
                    self?.textoParcial = texto
                }
            }
            captura = nova
            estado = .gravando
        } catch {
            nova.encerrar()
            try? FileManager.default.removeItem(at: destino)
            estado = .falhou(error.localizedDescription)
        }
    }

    func concluir(transcrever: (URL) async throws -> String) async -> String? {
        guard estado == .gravando, let captura else { return nil }

        captura.encerrar()
        self.captura = nil
        let gravado = captura.arquivoDeAudio
        let parcial = textoParcial.trimmingCharacters(in: .whitespacesAndNewlines)
        defer { try? FileManager.default.removeItem(at: gravado) }

        estado = .transcrevendo
        do {
            let refinado = try await transcrever(gravado).trimmingCharacters(in: .whitespacesAndNewlines)
            estado = .ocioso
            return refinado.isEmpty ? (parcial.isEmpty ? nil : parcial) : refinado
        } catch {
            estado = .ocioso
            return parcial.isEmpty ? nil : parcial
        }
    }

    /// Reconhecedor do idioma do app, e só se funcionar no próprio Mac.
    private static func reconhecedorLocal() -> SFSpeechRecognizer? {
        let candidatos = [
            SFSpeechRecognizer(locale: LocalizacaoDoApp.localeAtual),
            SFSpeechRecognizer(),
            SFSpeechRecognizer(locale: Locale(identifier: "pt_BR")),
        ]
        return candidatos
            .compactMap { $0 }
            .first { $0.isAvailable && $0.supportsOnDeviceRecognition }
    }

    func cancelar() {
        geracaoDeInicio += 1
        if let captura {
            captura.encerrar()
            try? FileManager.default.removeItem(at: captura.arquivoDeAudio)
        }
        captura = nil
        textoParcial = ""
        estado = .ocioso
    }

    func limparFalha() {
        if case .falhou = estado { estado = .ocioso }
    }

    private func autorizarMicrofone() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .audio)
        default: return false
        }
    }

    private func autorizarFala() async -> Bool {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: return true
        case .notDetermined:
            return await withCheckedContinuation { continuacao in
                SFSpeechRecognizer.requestAuthorization { status in
                    continuacao.resume(returning: status == .authorized)
                }
            }
        default: return false
        }
    }
}
