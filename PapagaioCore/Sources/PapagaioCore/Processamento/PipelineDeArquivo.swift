import Foundation
import os

/// Recebe closures porque a transcrição precisa do canal de origem e MotoresLocais alterna os modelos. O
/// pipeline transcreve, resume e persiste a gravação.
public struct PipelineDeArquivo: Sendable {
    private static let logger = Logger(subsystem: "PapagaioCore", category: "Pipeline")

    public enum Fase: Sendable, Equatable {
        case transcrevendo
        case diarizando
        case resolvendoFalantes
        case traduzindo
        case resumindo
        case salvando

        public var descricao: String {
            switch self {
            case .transcrevendo: "transcrevendo…"
            case .diarizando: "distinguindo falantes…"
            case .resolvendoFalantes: "resolvendo falantes pelo contexto…"
            case .traduzindo: "traduzindo…"
            case .resumindo: "resumindo…"
            case .salvando: "salvando…"
            }
        }
    }

    public typealias Transcrever = @Sendable (URL, String?) async throws -> [Trecho]
    /// Libera o modelo de transcrição depois que todos os canais deste arquivo foram processados.
    public typealias LiberarTranscricao = @Sendable () async -> Void
    public typealias Resumir = @Sendable ([Trecho]) async throws -> Resumo
    /// Variante que permite ao runtime pedir ao resumidor o idioma de saída.
    /// Mantemos `Resumir` para preservar os testes e os chamadores legados.
    public typealias ResumirNoIdioma = @Sendable ([Trecho], IdiomaDeProcessamento?) async throws -> Resumo
    /// Traduz a transcrição sem mudar a sua linha do tempo. A implementação local deve remover palavras
    /// do ASR, pois elas deixam de corresponder ao texto traduzido mostrado na interface.
    public typealias Traduzir = @Sendable ([Trecho], IdiomaDeProcessamento) async throws -> [Trecho]
    /// Diariza **um canal** de áudio e devolve quem falou quando.
    public typealias Diarizar = @Sendable (URL) async throws -> [SegmentoDeFalante]

    /// Costure falas entre vizinhos da mesma voz sem inferência. Use Qwen só para casos restantes entre
    /// vozes diferentes. Descarregue Whisper antes de carregar Qwen e reaproveite o contexto no resumo para
    /// evitar carga dupla.
    public typealias ResolverFalantes = @Sendable (Arquivo) async throws -> Arquivo

    private let armazenamento: Armazenamento
    private let transcrever: Transcrever
    private let liberarTranscricao: LiberarTranscricao?
    private let resumir: Resumir
    private let resumirNoIdioma: ResumirNoIdioma?
    private let traducaoAutomatica: ConfiguracaoDeTraducaoAutomatica
    private let traduzir: Traduzir?
    private let diarizar: Diarizar?
    private let resolverFalantes: ResolverFalantes?
    private let repositorio: any ArquivoRepository
    private let idTranscricao: String
    private let idResumo: String

    public init(
        armazenamento: Armazenamento,
        repositorio: any ArquivoRepository,
        idTranscricao: String,
        idResumo: String,
        transcrever: @escaping Transcrever,
        resumir: @escaping Resumir,
        resumirNoIdioma: ResumirNoIdioma? = nil,
        traducaoAutomatica: ConfiguracaoDeTraducaoAutomatica = .init(
            habilitada: false,
            idiomaPadrao: .portugues
        ),
        traduzir: Traduzir? = nil,
        diarizar: Diarizar? = nil,
        resolverFalantes: ResolverFalantes? = nil,
        liberarTranscricao: LiberarTranscricao? = nil
    ) {
        self.armazenamento = armazenamento
        self.repositorio = repositorio
        self.idTranscricao = idTranscricao
        self.idResumo = idResumo
        self.transcrever = transcrever
        self.liberarTranscricao = liberarTranscricao
        self.resumir = resumir
        self.resumirNoIdioma = resumirNoIdioma
        self.traducaoAutomatica = traducaoAutomatica
        self.traduzir = traduzir
        self.diarizar = diarizar
        self.resolverFalantes = resolverFalantes
    }

    /// Persiste ao fim de cada etapa para sobreviver a interrupções e falhas do Qwen. Salva só os
    /// resultados do pipeline para preservar edições manuais concorrentes.
    @discardableResult
    public func processar(
        _ arquivo: Arquivo,
        gerarResumoAutomatico: Bool = true,
        aoProgredir: @Sendable (Fase) -> Void = { _ in }
    ) async throws -> Arquivo {
        var atualizado = arquivo

        // Pontos de desistência entre as fases. O whisper e o Qwen são blocos síncronos e longos: uma vez
        // dentro deles, nada os interrompe.
        try Task.checkCancellation()

        aoProgredir(.transcrevendo)
        let antesDosFalantes: [Trecho]
        do {
            // A extração usa apenas o áudio; só o alinhamento depende do Whisper.
            async let segmentosDiarizados = extrairSegmentosDiarizados(do: arquivo)
            do {
                atualizado.trechos = try await transcrever(arquivo)
            } catch {
                await liberarTranscricao?()
                try Task.checkCancellation()
                // A saída do escopo cancela e aguarda a diarização pendente.
                throw error
            }
            await liberarTranscricao?()

            atualizado.engineTranscricao = idTranscricao
            // Num reprocessamento, o resumo antigo não descreve a transcrição nova.
            atualizado.resumo = nil
            atualizado.engineResumo = nil
            try Task.checkCancellation()
            try await repositorio.salvarResultadoDoProcessamento(atualizado, partes: .tudo)

            try Task.checkCancellation()
            aoProgredir(.diarizando)
            antesDosFalantes = atualizado.trechos
            let resultados = try await segmentosDiarizados
            try Task.checkCancellation()
            atualizado = aplicarDiarizacao(atualizado, resultados: resultados)
        }

        // Reusa o Qwen na resolução contextual e no resumo. Se a atribuição falhar, preserva a
        // transcrição com voz desconhecida.
        if let resolverFalantes {
            try Task.checkCancellation()
            aoProgredir(.resolvendoFalantes)
            atualizado.trechos = (try? await resolverFalantes(atualizado))?.trechos ?? atualizado.trechos
        }

        try Task.checkCancellation()
        if atualizado.trechos != antesDosFalantes {
            try await repositorio.salvarResultadoDoProcessamento(atualizado, partes: .transcricao)
        }

        // Só depois de detectar uma divergência é que a preferência explícita pode pedir uma tradução
        // local.
        let idiomaDetectado = DetectorDeIdiomaDaTranscricao.detectar(em: atualizado.trechos)
        let deveTraduzir = DetectorDeIdiomaDaTranscricao.deveTraduzir(
            idiomaDetectado: idiomaDetectado,
            configuracao: traducaoAutomatica
        )
        var traduziuComSucesso = false
        if deveTraduzir, let traduzir {
            aoProgredir(.traduzindo)
            // Opcional como as outras etapas decorativas: a tradução falha com facilidade (contagem de
            // itens diferente, JSON inválido) e a transcrição original, já salva, continua valendo.
            do {
                atualizado.trechos = try await traduzir(
                    atualizado.trechos,
                    traducaoAutomatica.idiomaPadrao
                )
                traduziuComSucesso = true
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                Self.logger.error(
                    "Tradução falhou; a transcrição original foi mantida: \(error.localizedDescription, privacy: .public)"
                )
            }
            if traduziuComSucesso {
                try Task.checkCancellation()
                aoProgredir(.salvando)
                try await repositorio.salvarResultadoDoProcessamento(atualizado, partes: .transcricao)
            }
        }

        // Sem fala reconhecida não há o que resumir — e mandar transcrição vazia para o Qwen produz um
        // resumo inventado.
        guard gerarResumoAutomatico, !atualizado.trechos.isEmpty else { return atualizado }

        try Task.checkCancellation()

        aoProgredir(.resumindo)
        let idiomaDoResumo: IdiomaDeProcessamento? =
            traducaoAutomatica.habilitada && (
                traduziuComSucesso || DetectorDeIdiomaDaTranscricao.correspondeAoIdiomaPadrao(
                    idiomaDetectado: idiomaDetectado,
                    configuracao: traducaoAutomatica
                )
            )
            ? traducaoAutomatica.idiomaPadrao
            : DetectorDeIdiomaDaTranscricao.idiomaDeProcessamento(idiomaDetectado)
        atualizado.resumo = try await gerarResumo(de: atualizado.trechos, idioma: idiomaDoResumo)
        atualizado.engineResumo = idResumo

        try Task.checkCancellation()
        aoProgredir(.salvando)
        // Só o resumo: a transcrição pode ter sido corrigida à mão enquanto o Qwen trabalhava.
        try await repositorio.salvarResultadoDoProcessamento(atualizado, partes: .resumo)
        return atualizado
    }

    /// Gera um resumo novo para a transcrição que já existe, sem passar pelo Whisper nem pela
    /// diarização. É o que "Gerar novo resumo" precisa: refazer a transcrição ali descartava trechos
    /// corrigidos à mão, falas fundidas e falantes preservados.
    @discardableResult
    public func resumirExistente(
        _ arquivo: Arquivo,
        aoProgredir: @Sendable (Fase) -> Void = { _ in }
    ) async throws -> Arquivo {
        guard !arquivo.trechos.isEmpty else { return arquivo }
        try Task.checkCancellation()

        aoProgredir(.resumindo)
        let idiomaDetectado = DetectorDeIdiomaDaTranscricao.detectar(em: arquivo.trechos)
        let idioma: IdiomaDeProcessamento? =
            traducaoAutomatica.habilitada && DetectorDeIdiomaDaTranscricao.correspondeAoIdiomaPadrao(
                idiomaDetectado: idiomaDetectado,
                configuracao: traducaoAutomatica
            )
            ? traducaoAutomatica.idiomaPadrao
            : DetectorDeIdiomaDaTranscricao.idiomaDeProcessamento(idiomaDetectado)

        var atualizado = arquivo
        atualizado.resumo = try await gerarResumo(de: arquivo.trechos, idioma: idioma)
        atualizado.engineResumo = idResumo

        try Task.checkCancellation()
        aoProgredir(.salvando)
        try await repositorio.salvarResultadoDoProcessamento(atualizado, partes: .resumo)
        return atualizado
    }

    private func gerarResumo(
        de trechos: [Trecho],
        idioma: IdiomaDeProcessamento?
    ) async throws -> Resumo {
        if let resumirNoIdioma {
            return try await resumirNoIdioma(trechos, idioma)
        }
        return try await resumir(trechos)
    }

    /// Atribua voz pelos timestamps salvos e mantenha o texto se faltarem modelos, fala ou timestamps.
    /// Costure a mesma voz sempre e resolva fronteiras entre vozes distintas se a closure contextual estiver
    /// disponível.
    @discardableResult
    public func diarizarExistente(_ arquivo: Arquivo) async -> Arquivo {
        guard let resultados = try? await extrairSegmentosDiarizados(do: arquivo) else { return arquivo }
        let diarizado = aplicarDiarizacao(arquivo, resultados: resultados)
        guard let resolverFalantes else { return diarizado }
        return (try? await resolverFalantes(diarizado)) ?? diarizado
    }

    // MARK: - Escolha do insumo

    /// Prefere canais separados para distinguir eu de interlocutor pela origem. A mixagem serve de fallback.
    private func transcrever(_ arquivo: Arquivo) async throws -> [Trecho] {
        let canais = canaisSeparados(do: arquivo)
        let temMicrofone = canais.microfone != nil
        let temSistema = canais.sistema != nil

        if temMicrofone {
            // Aplica AEC quando o usuário NÃO estava com fones e há áudio do sistema — o eco do
            // alto-falante vaza para o microfone e prejudica a transcrição.
            var urlMicrofone = canais.microfone!
            var microfoneLimpo: URL?
            // O PCM limpo é temporário (≈ 230 MB por hora): some assim que o
            // microfone foi transcrito, em sucesso, erro ou cancelamento.
            defer {
                if let microfoneLimpo {
                    try? FileManager.default.removeItem(at: microfoneLimpo)
                }
            }
            if arquivo.usavaFones == false, temSistema {
                // O cancelamento de eco é uma melhoria, não um requisito: um `sistema.caf` truncado ou
                // ilegível não pode derrubar a transcrição do microfone, que é o canal principal.
                do {
                    let limpo = try await aplicarAEC(
                        microfoneURL: canais.microfone!,
                        sistemaURL: canais.sistema!
                    )
                    microfoneLimpo = limpo
                    urlMicrofone = limpo
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    Self.logger.error(
                        "Cancelamento de eco falhou; transcrevendo o microfone original: \(error.localizedDescription, privacy: .public)"
                    )
                }
            }
            let doMicrofone = try await transcrever(urlMicrofone, Speaker.eu)
            // O canal do sistema é acessório: se ele estiver corrompido — tap que morreu no meio, arquivo
            // só com cabeçalho — a conversa ainda tem o microfone, que é o principal.
            var doSistema: [Trecho] = []
            if let urlSistema = canais.sistema {
                do {
                    doSistema = try await transcrever(urlSistema, Speaker.interlocutor)
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    try Task.checkCancellation()
                }
            }
            // Repetição em cascata é artefato do Whisper por canal: limpar antes de mesclar evita que a
            // cópia de um canal "separe" as do outro e escape do filtro.
            return Segmentacao.mesclarCanais(
                microfone: FiltroDeRepeticao.remover(doMicrofone),
                sistema: FiltroDeRepeticao.remover(doSistema)
            )
        }

        let mixagem = Self.arquivoDeCanalUnico(em: armazenamento.resolver(relativo: arquivo.pastaRelativa))
        guard FileManager.default.fileExists(atPath: mixagem.path) else {
            throw ErroCaptura.arquivoInvalido("não há áudio em \(arquivo.pastaRelativa)")
        }
        // Canal único (mixagem legada ou importado): não dá para saber quem falou. `nil` é honesto;
        // inventar "eu" atribuiria as falas do interlocutor ao usuário.
        return Segmentacao.agrupar(FiltroDeRepeticao.remover(try await transcrever(mixagem, nil)))
    }

    private typealias SegmentosDiarizados = (
        microfone: [SegmentoDeFalante], sistema: [SegmentoDeFalante], mixagem: [SegmentoDeFalante]
    )

    /// Com canais separados, diariza cada áudio na origem. Arquivos importados
    /// ou legados podem ter apenas a mixagem para distinguir as vozes.
    private func extrairSegmentosDiarizados(do arquivo: Arquivo) async throws -> SegmentosDiarizados {
        guard let diarizar else { return ([], [], []) }
        let canais = canaisSeparados(do: arquivo)

        func extrair(_ url: URL?) async throws -> [SegmentoDeFalante] {
            try Task.checkCancellation()
            guard let url else { return [] }
            do {
                return try await diarizar(url)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                try Task.checkCancellation()
                // Falha acústica é decorativa e fica restrita a este canal.
                return []
            }
        }

        if canais.microfone == nil, canais.sistema == nil {
            let url = Self.arquivoDeCanalUnico(em: armazenamento.resolver(relativo: arquivo.pastaRelativa))
            return ([], [], try await extrair(url))
        }
        let microfone = try await extrair(canais.microfone)
        let sistema = try await extrair(canais.sistema)
        return (microfone, sistema, [])
    }

    private func aplicarDiarizacao(_ arquivo: Arquivo, resultados: SegmentosDiarizados) -> Arquivo {
        let (microfone, sistema, mixagem) = resultados
        guard !microfone.isEmpty || !sistema.isEmpty || !mixagem.isEmpty else { return arquivo }

        let trechos = arquivo.trechos.map { trecho -> Trecho in
            guard !trecho.palavras.isEmpty else { return trecho }
            let segmentosBrutos: [SegmentoDeFalante]
            let canalPrefixo: String?
            if let speaker = trecho.speaker {
                segmentosBrutos = speaker == Speaker.eu ? microfone : sistema
                canalPrefixo = speaker
            } else {
                // Sem canal de origem não há de onde escolher: as vozes da mixagem são a única
                // atribuição possível.
                segmentosBrutos = mixagem
                canalPrefixo = nil
            }
            guard !segmentosBrutos.isEmpty else { return trecho }
            // Namespacing: prefixa o falanteId com o canal de origem para que labels independentes (S1 no
            // microfone vs S1 no sistema) nunca colidam.
            let segmentos = segmentosBrutos.map { seg in
                if let prefixo = canalPrefixo {
                    return SegmentoDeFalante(
                        falanteId: "\(prefixo)-\(seg.falanteId)",
                        inicio: seg.inicio,
                        fim: seg.fim
                    )
                }
                return seg
            }
            return trecho.comPalavras(
                AlinhamentoDeFalantes.atribuir(palavras: trecho.palavras, a: segmentos)
            )
        }
        var diarizado = arquivo
        diarizado.trechos = trechos
        // Costure entre vizinhos da mesma voz sem consumir inferência. Casos entre falantes distintos podem
        // usar resolverFalantes.
        return ResolvedorDeFalantes.costurarVozesIguais(diarizado)
    }

    /// Os caminhos dos canais separados com conteúdo, na convenção nova
    /// (`microfone.wav` + `sistema.m4a`) com fallback nos nomes legados.
    private func canaisSeparados(do arquivo: Arquivo) -> (microfone: URL?, sistema: URL?) {
        let pasta = armazenamento.resolver(relativo: arquivo.pastaRelativa)
        // Prefere os canais separados atuais e mantém os nomes antigos como fallback para gravações
        // existentes.
        let microfone = Self.primeiroComConteudo(pasta, [
            Armazenamento.Nome.microfone,
            Armazenamento.Nome.pcmMicrofone,
        ])
        let sistema = Self.primeiroComConteudo(pasta, [
            Armazenamento.Nome.sistema,
            Armazenamento.Nome.sistemaM4ALegado,
            Armazenamento.Nome.wavSistema,
            Armazenamento.Nome.pcmSistema,
        ])
        return (
            Self.temConteudo(microfone) ? microfone : nil,
            Self.temConteudo(sistema) ? sistema : nil
        )
    }

    private static func temConteudo(_ url: URL) -> Bool {
        guard let atributos = try? FileManager.default.attributesOfItem(atPath: url.path),
              let tamanho = atributos[.size] as? Int64
        else { return false }
        return tamanho > 0
    }

    /// Primeiro candidato que existe com conteúdo — a nova convenção primeiro, os legados como fallback
    /// natural.
    private static func primeiroComConteudo(_ pasta: URL, _ candidatos: [String]) -> URL {
        for nome in candidatos {
            let url = pasta.appendingPathComponent(nome)
            if temConteudo(url) { return url }
        }
        return pasta.appendingPathComponent(candidatos.first ?? "")
    }

    /// O arquivo único quando não há canais separados: a mixagem legada
    /// (`gravacao.m4a`) ou o importado copiado como veio (`gravacao.<ext>`).
    private static func arquivoDeCanalUnico(em pasta: URL) -> URL {
        let mixagem = pasta.appendingPathComponent(Armazenamento.Nome.mixagem)
        if temConteudo(mixagem) { return mixagem }
        let conteudo = (try? FileManager.default.contentsOfDirectory(
            at: pasta, includingPropertiesForKeys: nil
        )) ?? []
        if let importado = conteudo.first(where: {
            $0.lastPathComponent.hasPrefix(Armazenamento.Nome.prefixoImportado + ".")
        }) {
            return importado
        }
        return mixagem
    }

    /// Aplica cancelamento de eco acústico no sinal do microfone usando o sinal do sistema como referência.
    /// Devolve a URL de um arquivo PCM temporário com o microfone limpo.
    private func aplicarAEC(
        microfoneURL: URL,
        sistemaURL: URL
    ) async throws -> URL {
        let micAmostras = try await DecodificadorDeAudio.amostras(de: microfoneURL)
        let sisAmostras = try await DecodificadorDeAudio.amostras(de: sistemaURL)

        let cancelador = CanceladorDeEco(tamanhoBloco: 512, comprimentoFiltro: 4096)
        // Mantém a duração do microfone mesmo quando o tap termina antes.
        // O bloco final é completado só para o filtro; o padding não vai ao áudio.
        let limpa = try cancelador.processar(microfone: micAmostras, sistema: sisAmostras)

        // Fora da pasta da gravação: lá o arquivo ficava para sempre, aparecia no Finder e entrava nas
        // exportações.
        let urlLimpa = FileManager.default.temporaryDirectory
            .appendingPathComponent("microfone_aec-\(UUID().uuidString).pcm")
        let dados = limpa.withUnsafeBytes { Data($0) }
        try dados.write(to: urlLimpa, options: .atomic)
        return urlLimpa
    }
}
