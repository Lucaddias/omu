import Foundation
import Observation
import PapagaioCore

/// Controla os downloads opcionais de transcrição e resumo separadamente.
@MainActor
@Observable
final class ModelosViewModel {
    private(set) var resultado: ResultadoPreflight?
    private(set) var progresso: ProgressoDownload?
    private(set) var erro: String?
    private(set) var pesoEmDownload: PesoDeModelo?
    var baixando: Bool { pesoEmDownload != nil }
    var baixandoResumo: Bool { pesoEmDownload == Pesos.qwen35_9B }
    private(set) var motor: MotorDeTranscricao
    private(set) var modeloWhisper: ModeloWhisper
    private var idDoDownload: UUID?

    /// Pasta escolhida pelo usuário, quando houver. `nil` significa "usar a do
    /// container", que é onde o download deposita.
    private(set) var pastaEscolhida: URL?

    /// Chamado quando um download deixa os modelos prontos: quem esperava
    /// por eles (a fila de processamento) pode continuar.
    var aoFicarPronto: (@MainActor () -> Void)?

    /// O modelo de resumo é opcional para a transcrição.
    private(set) var modo: ModoDeResumo
    /// Chamado quando a escolha muda: quem processa (a `Biblioteca`) acompanha.
    var aoMudarModo: (@MainActor (ModoDeResumo) -> Void)?

    private let pastaDoContainer: URL
    private let download: DownloadDeModelos
    private let preferencias: UserDefaults
    /// Injetável: os testes simulam um Mac que alcança a nuvem privada.
    private let disponibilidadeDaNuvem: @MainActor () -> DisponibilidadeDaNuvemPrivada
    private let guardarPastaEscolhida: @MainActor (URL) throws -> URL?
    private let esquecerPastaEscolhida: @MainActor () -> Void
    private var tarefa: Task<Void, Never>?

#if OMU_PERF
    init(pastaDoContainer: URL, ignorarPastaEscolhidaPersistida: Bool) {
        self.pastaDoContainer = pastaDoContainer
        self.download = DownloadDeModelos(pastaDeModelos: pastaDoContainer)
        let pastaEscolhida = ignorarPastaEscolhidaPersistida ? nil : PastaDeModelosDoUsuario.resolver()
        self.pastaEscolhida = pastaEscolhida
        self.preferencias = .standard
        self.disponibilidadeDaNuvem = { NuvemPrivada.disponibilidade }
        self.guardarPastaEscolhida = { url in
            try PastaDeModelosDoUsuario.guardar(url)
            return PastaDeModelosDoUsuario.resolver()
        }
        self.esquecerPastaEscolhida = { PastaDeModelosDoUsuario.esquecer() }
        self.motor = PerfProbe.ativada ? .whisper : .escolhido()
        self.modeloWhisper = .escolhido()
        self.modo = PerfProbe.ativada ? .local : PreferenciaDeResumo.modoAtivo()
    }
#else
    init(
        pastaDoContainer: URL,
        ignorarPastaEscolhidaPersistida: Bool = false,
        preferencias: UserDefaults = .standard,
        disponibilidadeDaNuvem: @escaping @MainActor () -> DisponibilidadeDaNuvemPrivada = { NuvemPrivada.disponibilidade },
        guardarPastaEscolhida: @escaping @MainActor (URL) throws -> URL? = { url in
            try PastaDeModelosDoUsuario.guardar(url)
            return PastaDeModelosDoUsuario.resolver()
        },
        esquecerPastaEscolhida: @escaping @MainActor () -> Void = { PastaDeModelosDoUsuario.esquecer() }
    ) {
        self.pastaDoContainer = pastaDoContainer
        self.download = DownloadDeModelos(pastaDeModelos: pastaDoContainer)
        let pastaEscolhida = ignorarPastaEscolhidaPersistida ? nil : PastaDeModelosDoUsuario.resolver()
        self.pastaEscolhida = pastaEscolhida
        self.preferencias = preferencias
        self.disponibilidadeDaNuvem = disponibilidadeDaNuvem
        self.guardarPastaEscolhida = guardarPastaEscolhida
        self.esquecerPastaEscolhida = esquecerPastaEscolhida
        self.motor = .escolhido(em: preferencias)
        self.modeloWhisper = .escolhido(em: preferencias)
        self.modo = PreferenciaDeResumo.modoAtivo(
            em: preferencias,
            disponibilidade: disponibilidadeDaNuvem()
        )
    }
#endif

    /// A pasta que vale agora. O download só escreve no container: gravar dentro
    /// da pasta do usuário mexeria em arquivos que não são do app.
    var pasta: URL { pastaEscolhida ?? pastaDoContainer }

    /// Se o modelo local de resumo (Qwen) está válido na pasta ativa.
    var qwenBaixado: Bool {
        Preflight(pastaDeModelos: pasta).pesoValido(Pesos.qwen35_9B, verificarChecksum: false)
    }

    var pronto: Bool { resultado == .pronto || resultado == .termicoCritico }

    nonisolated static func formatarTamanho(
        _ bytes: Int64, locale: Locale = LocalizacaoDoApp.localeAtual
    ) -> String {
        if bytes < 1_000_000_000 {
            return String(format: "%.0f MB", locale: locale, Double(bytes) / 1_000_000)
        }
        return String(format: "%.1f GB", locale: locale, Double(bytes) / 1_000_000_000)
    }

    /// Verificação barata: tamanho em disco, não SHA-256 dos pesos (ver a nota
    /// em `Preflight.pesoValido`).
    func verificar() {
        resultado = Preflight(pastaDeModelos: pasta).avaliar(
            pesos: motor == .apple ? [] : [modeloWhisper.peso],
            ramMinima: motor == .apple ? 0 : Preflight.ramMinimaNaNuvem
        )
        if pastaEscolhida == nil,
           Preflight(pastaDeModelos: pastaDoContainer).pesoValido(modeloWhisper.peso, verificarChecksum: false) {
            limparPesosObsoletosDoContainer()
        }
    }

    /// Libera o espaço da versão anterior quando o container volta a ter o Whisper ativo.
    func limparPesosObsoletosDoContainer() {
        guard pastaEscolhida == nil else { return }
        let fm = FileManager.default
        for nome in Pesos.nomesObsoletosDeWhisper {
            let peso = pastaDoContainer.appendingPathComponent(nome)
            for url in [peso, peso.appendingPathExtension("parcial")] {
                guard let atributos = try? fm.attributesOfItem(atPath: url.path),
                      atributos[.type] as? FileAttributeType == .typeRegular else { continue }
                try? fm.removeItem(at: url)
            }
        }
    }

    // MARK: - Modo de resumo

    /// A nuvem privada da Apple pode ser oferecida neste Mac, neste build.
    var nuvemDisponivel: Bool { disponibilidadeDaNuvem() == .disponivel }

    func escolherMotor(_ novo: MotorDeTranscricao) {
        guard motor != novo else { return }
        novo.guardar(em: preferencias)
        motor = novo
        atualizarTranscricao()
    }

    func escolherModelo(_ novo: ModeloWhisper) {
        guard modeloWhisper != novo else { return }
        novo.guardar(em: preferencias)
        modeloWhisper = novo
        atualizarTranscricao()
    }

    private func atualizarTranscricao() {
        if !baixandoResumo { cancelar() }
        erro = nil
        verificar()
        if pronto { aoFicarPronto?() }
    }

    /// Por que a nuvem privada não pode ser oferecida, quando não pode.
    var motivoDaNuvemIndisponivel: String { disponibilidadeDaNuvem().mensagem }

    /// Guarda a escolha e reavalia o que falta: trocar para a nuvem pode
    /// deixar tudo pronto na hora, sem baixar o Qwen.
    func escolherModo(_ novo: ModoDeResumo) {
        // Um download em curso foi pedido para o modo anterior: seguiria
        // baixando o Qwen em segundo plano depois de a pessoa dispensá-lo.
        // O que já desceu fica em disco e é retomado se voltar a ser pedido.
        if baixandoResumo { cancelar() }
        PreferenciaDeResumo.guardar(novo, em: preferencias)
        modo = novo
        verificar()
        aoMudarModo?(novo)
        if pronto { aoFicarPronto?() }
    }

    /// O Qwen que o próprio Ōmu baixou — o único que ele pode apagar.
    private var modeloLocalDoApp: URL {
        pastaDoContainer.appendingPathComponent(Pesos.qwen35_9B.nomeArquivo)
    }

    /// Há o que liberar: o Qwen (ou um download dele pela metade) na pasta
    /// do app, sem uso enquanto o resumo é feito pela nuvem.
    var podeRemoverModeloLocal: Bool {
        guard modo == .nuvemPrivada, !baixando else { return false }
        let fm = FileManager.default
        return fm.fileExists(atPath: modeloLocalDoApp.path)
            || fm.fileExists(atPath: modeloLocalDoApp.appendingPathExtension("parcial").path)
    }

    /// Apaga o Qwen da pasta do app. Nunca toca na pasta escolhida pela
    /// pessoa: aqueles arquivos não são do Ōmu.
    func removerModeloLocal() {
        guard podeRemoverModeloLocal else { return }
        let fm = FileManager.default
        do {
            for url in [modeloLocalDoApp, modeloLocalDoApp.appendingPathExtension("parcial")]
            where fm.fileExists(atPath: url.path) {
                try fm.removeItem(at: url)
            }
            erro = nil
        } catch {
            erro = "Não foi possível remover o modelo local: %@".localized(error.localizedDescription)
        }
        verificar()
    }

    /// - Important: `url` precisa vir do `.fileImporter` com o acesso
    ///   security-scoped **já aberto** por quem chama.
    func escolher(_ url: URL) {
        do {
            pastaEscolhida = try guardarPastaEscolhida(url)
            erro = nil
        } catch {
            erro = "Não foi possível guardar a pasta escolhida: %@".localized(error.localizedDescription)
        }
        verificar()
        if pronto { aoFicarPronto?() }
    }

    func usarOContainer() {
        esquecerPastaEscolhida()
        pastaEscolhida = nil
        verificar()
        if pronto { aoFicarPronto?() }
    }

    var faltando: [PesoDeModelo] {
        if case let .pesosFaltando(pesos) = resultado { return pesos }
        return []
    }

    func baixar() {
        guard let peso = faltando.first else { return }
        baixar(peso)
    }

    func baixarResumo() {
        guard modo == .local, !qwenBaixado else { return }
        let resultado = Preflight(pastaDeModelos: pasta).avaliar(pesos: [Pesos.qwen35_9B])
        guard case .pesosFaltando = resultado else {
            erro = resultado.mensagem
            return
        }
        baixar(Pesos.qwen35_9B)
    }

    private func baixar(_ peso: PesoDeModelo) {
        guard !baixando else { return }
        // O downloader escreve no container. Baixar enquanto uma pasta do
        // usuário está ativa deixaria um peso em cada lugar, e os motores só
        // olham para uma pasta.
        guard pastaEscolhida == nil else {
            erro = "Falta um modelo na pasta escolhida. Complete a pasta ou volte a usar a pasta do app para baixar.".localized
            return
        }

        let id = UUID()
        idDoDownload = id
        pesoEmDownload = peso
        erro = nil
        amostrasDeVelocidade.removeAll()
        ultimaLeitura = nil
        restanteDoDownload = nil
        tarefa = Task {
            do {
                _ = try await download.baixar(peso) { andamento in
                    Task { @MainActor in
                        guard self.idDoDownload == id else { return }
                        self.registrarVelocidade(de: andamento)
                        self.progresso = andamento
                    }
                }
            } catch is CancellationError {
                // A troca de perfil preserva o parcial para a próxima tentativa.
            } catch {
                guard idDoDownload == id else { return }
                erro = "\(error)"
            }
            guard idDoDownload == id else { return }
            idDoDownload = nil
            tarefa = nil
            progresso = nil
            pesoEmDownload = nil
            verificar()
            if pronto { aoFicarPronto?() }
        }
    }

    /// Quanto falta do download, em segundos, ou `nil` sem medida ainda.
    ///
    /// Mesma ideia da estimativa de transcrição: em vez de supor uma
    /// velocidade, mede a que está acontecendo. A média móvel das últimas
    /// amostras evita que uma oscilação momentânea de rede faça o tempo
    /// restante pular de "2 min" para "40 min" e voltar.
    private(set) var restanteDoDownload: TimeInterval?

    /// Bytes por segundo das últimas leituras.
    private var amostrasDeVelocidade: [Double] = []
    private var ultimaLeitura: (bytes: Int64, quando: Date)?

    private func registrarVelocidade(de andamento: ProgressoDownload) {
        let agora = Date()
        defer { ultimaLeitura = (andamento.bytesRecebidos, agora) }

        guard let anterior = ultimaLeitura else { return }
        // Retomada de download muda o total de bytes para trás; nesse caso a
        // diferença é negativa e não descreve velocidade nenhuma.
        let bytes = Double(andamento.bytesRecebidos - anterior.bytes)
        let segundos = agora.timeIntervalSince(anterior.quando)
        guard bytes > 0, segundos > 0.2 else { return }

        amostrasDeVelocidade.append(bytes / segundos)
        if amostrasDeVelocidade.count > 8 {
            amostrasDeVelocidade.removeFirst(amostrasDeVelocidade.count - 8)
        }

        let media = amostrasDeVelocidade.reduce(0, +) / Double(amostrasDeVelocidade.count)
        guard media > 0 else { return }
        let faltam = Double(andamento.bytesTotais - andamento.bytesRecebidos)
        restanteDoDownload = max(0, faltam / media)
    }

    func cancelar() {
        idDoDownload = nil
        tarefa?.cancel()
        tarefa = nil
        pesoEmDownload = nil
        progresso = nil
    }

    /// Quanto já existe em disco de cada peso ainda incompleto — o download
    /// retoma daí, e dizer isso evita a impressão de que 10 GB foram perdidos.
    func bytesJaBaixados(de peso: PesoDeModelo) async -> Int64 {
        await download.bytesParciais(de: peso)
    }
}
