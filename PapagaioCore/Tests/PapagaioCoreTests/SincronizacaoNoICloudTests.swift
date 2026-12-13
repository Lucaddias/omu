import AVFoundation
import Foundation
import SwiftData
import Testing
@testable import PapagaioCore

// MARK: - Espaço pessoal comum

@Test("Sem espaço anunciado, o aparelho publica o seu")
func espacoPessoalPublicaQuandoNaoHaAnuncio() {
    let local = EspacoID()
    #expect(EspacoPessoalNoICloud.decidir(local: local, compartilhado: nil) == .publicar(local))
    #expect(EspacoPessoalNoICloud.decidir(local: local, compartilhado: "lixo") == .publicar(local))
}

@Test("Espaço anunciado por outro aparelho é adotado; o mesmo é mantido")
func espacoPessoalAdotaOuMantem() {
    let local = EspacoID()
    let remoto = EspacoID()
    #expect(EspacoPessoalNoICloud.decidir(
        local: local, compartilhado: remoto.rawValue.uuidString
    ) == .adotar(remoto))
    #expect(EspacoPessoalNoICloud.decidir(
        local: local, compartilhado: local.rawValue.uuidString
    ) == .manter)
}

@Test("Um espaço excluído aqui não é adotado de volta")
func espacoPessoalNaoAdotaExcluido() {
    let local = EspacoID()
    let excluido = EspacoID()
    #expect(EspacoPessoalNoICloud.decidir(
        local: local,
        compartilhado: excluido.rawValue.uuidString,
        excluidos: [excluido]
    ) == .publicar(local))
}

// MARK: - Repositório

private func repositorioEmMemoria() throws -> (SwiftDataRepository, ModelContainer) {
    let container = try SwiftDataRepository.containerLocal(
        nome: "SincronizacaoTeste-\(UUID().uuidString)",
        emMemoria: true
    )
    return (SwiftDataRepository(modelContainer: container), container)
}

@Test("Mover arquivos leva ativos e lixeira para o espaço comum")
func moverArquivosEntreEspacos() async throws {
    let (repo, _) = try repositorioEmMemoria()
    let antigo = EspacoID()
    let comum = EspacoID()
    let outro = EspacoID()
    let ativo = Arquivo(titulo: "ativo", pastaRelativa: "", espaco: antigo)
    let naLixeira = Arquivo(titulo: "lixeira", pastaRelativa: "", espaco: antigo, apagadoEm: Date())
    let alheio = Arquivo(titulo: "equipe", pastaRelativa: "", espaco: outro)
    for arquivo in [ativo, naLixeira, alheio] { try await repo.salvar(arquivo) }

    let movidos = try await repo.moverArquivos(doEspaco: antigo, para: comum)

    #expect(movidos == 2)
    #expect(try await repo.listar(espaco: antigo).isEmpty)
    #expect(try await repo.listar(espaco: comum).map(\.id) == [ativo.id])
    #expect(try await repo.listarNaLixeira(espaco: comum).map(\.id) == [naLixeira.id])
    #expect(try await repo.listar(espaco: outro).map(\.id) == [alheio.id])
    #expect(try await repo.moverArquivos(doEspaco: antigo, para: comum) == 0)
}

@MainActor
private func identificadoresDosFilhos(_ container: ModelContainer) throws -> Set<PersistentIdentifier> {
    let contexto = ModelContext(container)
    let trechos = try contexto.fetch(FetchDescriptor<TrechoPersistido>()).map(\.persistentModelID)
    let notas = try contexto.fetch(FetchDescriptor<NotaPersistida>()).map(\.persistentModelID)
    let insights = try contexto.fetch(FetchDescriptor<InsightPersistido>()).map(\.persistentModelID)
    return Set(trechos + notas + insights)
}

@Test("Renomear não regrava trechos, notas nem resumo")
func salvarNaoRegravaFilhosInalterados() async throws {
    let (repo, container) = try repositorioEmMemoria()
    var arquivo = Arquivo(
        titulo: "antes",
        pastaRelativa: "",
        espaco: EspacoID(),
        trechos: [
            Trecho(start: 0, end: 2, texto: "olá", speaker: Speaker.eu),
            Trecho(start: 2, end: 4, texto: "tudo bem", speaker: Speaker.interlocutor),
        ],
        notas: [NotaDaConversa(texto: "lembrar", start: 1)],
        resumo: Resumo(
            titulo: "Resumo",
            visaoGeral: "Visão",
            temas: [Tema(titulo: "Tema", detalhe: "Detalhe")],
            citacoes: [],
            proximosPassos: [ProximoPasso(descricao: "Passo")]
        )
    )
    try await repo.salvar(arquivo)
    let antes = try await identificadoresDosFilhos(container)

    arquivo.titulo = "depois"
    try await repo.salvar(arquivo)

    #expect(try await identificadoresDosFilhos(container) == antes)
    #expect(try await repo.buscarCompleto(id: arquivo.id)?.titulo == "depois")
}

@Test("Mudar a transcrição regrava só os trechos")
func salvarRegravaSoOQueMudou() async throws {
    let (repo, container) = try repositorioEmMemoria()
    var arquivo = Arquivo(
        titulo: "conversa",
        pastaRelativa: "",
        espaco: EspacoID(),
        trechos: [Trecho(start: 0, end: 2, texto: "olá", speaker: Speaker.eu)],
        notas: [NotaDaConversa(texto: "nota", start: 1)]
    )
    try await repo.salvar(arquivo)
    let contexto = ModelContext(container)
    let notaAntes = try contexto.fetch(FetchDescriptor<NotaPersistida>()).map(\.persistentModelID)

    arquivo.trechos = [Trecho(start: 0, end: 2, texto: "olá, corrigido", speaker: Speaker.eu)]
    try await repo.salvar(arquivo)

    let completo = try #require(try await repo.buscarCompleto(id: arquivo.id))
    #expect(completo.trechos.map(\.texto) == ["olá, corrigido"])
    #expect(completo.notas.map(\.texto) == ["nota"])
    let notaDepois = try ModelContext(container).fetch(FetchDescriptor<NotaPersistida>()).map(\.persistentModelID)
    #expect(notaDepois == notaAntes)
    #expect(try ModelContext(container).fetchCount(FetchDescriptor<TrechoPersistido>()) == 1)
}

// MARK: - Áudio

private actor TransporteDeAudioEmMemoria: TransporteDeAudioNoICloud {
    var audios: [String: Data] = [:]
    var envios = 0
    var falharEnvio = false

    func enviar(id: String, arquivo: URL) async throws {
        if falharEnvio { throw URLError(.notConnectedToInternet) }
        audios[id] = try Data(contentsOf: arquivo)
        envios += 1
    }

    func baixar(id: String, para destino: URL) async throws -> Bool {
        guard let dados = audios[id] else { return false }
        try FileManager.default.createDirectory(
            at: destino.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try dados.write(to: destino)
        return true
    }

    func remover(id: String) async throws {
        audios[id] = nil
    }

    func definirFalha(_ falhar: Bool) { falharEnvio = falhar }
}

private func pastaTemporaria() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("AudioNoICloudTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

/// Um segundo de senoide, no formato do canal informado.
private func escreverTom(em url: URL, taxa: Double, canais: AVAudioChannelCount, frequencia: Double) throws {
    let formato = try #require(AVAudioFormat(standardFormatWithSampleRate: taxa, channels: canais))
    let quadros = AVAudioFrameCount(taxa)
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: formato, frameCapacity: quadros))
    buffer.frameLength = quadros
    for canal in 0..<Int(canais) {
        let amostras = try #require(buffer.floatChannelData?[canal])
        for i in 0..<Int(quadros) {
            amostras[i] = Float(0.3 * sin(2 * .pi * frequencia * Double(i) / taxa))
        }
    }
    let configuracao: [String: Any] = url.pathExtension == "wav"
        ? [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: taxa,
           AVNumberOfChannelsKey: canais, AVLinearPCMBitDepthKey: 16,
           AVLinearPCMIsFloatKey: false]
        : formato.settings
    let arquivo = try AVAudioFile(forWriting: url, settings: configuracao)
    try arquivo.write(from: buffer)
}

private func gravacaoDeExemplo(em armazenamento: Armazenamento, comSistema: Bool = true) throws -> Arquivo {
    let id = ArquivoID()
    let pasta = try armazenamento.criarPastaDaGravacao(id: id.rawValue)
    try escreverTom(
        em: pasta.appendingPathComponent(Armazenamento.Nome.microfone),
        taxa: 16_000, canais: 1, frequencia: 440
    )
    if comSistema {
        try escreverTom(
            em: pasta.appendingPathComponent(Armazenamento.Nome.sistema),
            taxa: 48_000, canais: 2, frequencia: 660
        )
    }
    return Arquivo(
        id: id,
        titulo: "Gravação",
        duracao: 1,
        pastaRelativa: Armazenamento.caminhoRelativo(id: id.rawValue),
        espaco: EspacoID()
    )
}

@Test("A mixagem dos dois canais vira um AAC mono de 16 kHz bem menor")
func compactadorMisturaCanais() async throws {
    let raiz = try pastaTemporaria()
    defer { try? FileManager.default.removeItem(at: raiz) }
    let armazenamento = Armazenamento(raiz: raiz)
    let arquivo = try gravacaoDeExemplo(em: armazenamento)
    let fontes = SincronizadorDeAudioNoICloud.fontes(de: arquivo, em: armazenamento)
    #expect(fontes.map(\.lastPathComponent) == [Armazenamento.Nome.microfone, Armazenamento.Nome.sistema])

    let destino = raiz.appendingPathComponent("saida.m4a")
    try await CompactadorDeAudio.compactar(fontes, em: destino)

    let lido = try AVAudioFile(forReading: destino)
    #expect(lido.fileFormat.channelCount == 1)
    #expect(lido.fileFormat.sampleRate == 16_000)
    let duracao = Double(lido.length) / lido.fileFormat.sampleRate
    #expect(abs(duracao - 1) < 0.15)
    let tamanhoFontes = try fontes.reduce(0) {
        $0 + (try $1.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
    }
    let tamanho = try destino.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
    #expect(tamanho > 0)
    #expect(tamanho * 10 < tamanhoFontes)
}

@Test("O áudio sobe uma vez e só volta a subir quando a gravação muda")
func audioSobeUmaVez() async throws {
    let raiz = try pastaTemporaria()
    defer { try? FileManager.default.removeItem(at: raiz) }
    let armazenamento = Armazenamento(raiz: raiz)
    let transporte = TransporteDeAudioEmMemoria()
    let sincronizador = SincronizadorDeAudioNoICloud(
        armazenamento: armazenamento,
        transporte: transporte,
        urlDoRegistro: raiz.appendingPathComponent("registro.json")
    )
    let arquivo = try gravacaoDeExemplo(em: armazenamento, comSistema: false)
    let semAudio = Arquivo(titulo: "Granola", pastaRelativa: "", espaco: arquivo.espaco)
    var naLixeira = try gravacaoDeExemplo(em: armazenamento, comSistema: false)
    naLixeira.apagadoEm = Date()

    #expect(await sincronizador.enviarPendentes([arquivo, semAudio, naLixeira]) == 1)
    #expect(await sincronizador.enviarPendentes([arquivo, semAudio, naLixeira]) == 0)
    #expect(await transporte.envios == 1)

    // Um novo sincronizador lê o registro do disco: reabrir o app não reenvia.
    let reaberto = SincronizadorDeAudioNoICloud(
        armazenamento: armazenamento,
        transporte: transporte,
        urlDoRegistro: raiz.appendingPathComponent("registro.json")
    )
    #expect(await reaberto.enviarPendentes([arquivo]) == 0)

    let microfone = try armazenamento.resolverSeguro(relativo: arquivo.pastaRelativa)
        .appendingPathComponent(Armazenamento.Nome.microfone)
    try escreverTom(em: microfone, taxa: 16_000, canais: 1, frequencia: 880)
    try FileManager.default.setAttributes(
        [.modificationDate: Date().addingTimeInterval(60)],
        ofItemAtPath: microfone.path
    )
    #expect(await reaberto.enviarPendentes([arquivo]) == 1)
}

@Test("Falha no envio é tentada de novo na próxima vez")
func audioFalhaETentaDeNovo() async throws {
    let raiz = try pastaTemporaria()
    defer { try? FileManager.default.removeItem(at: raiz) }
    let armazenamento = Armazenamento(raiz: raiz)
    let transporte = TransporteDeAudioEmMemoria()
    await transporte.definirFalha(true)
    let sincronizador = SincronizadorDeAudioNoICloud(
        armazenamento: armazenamento,
        transporte: transporte,
        urlDoRegistro: raiz.appendingPathComponent("registro.json")
    )
    let arquivo = try gravacaoDeExemplo(em: armazenamento, comSistema: false)

    #expect(await sincronizador.enviarPendentes([arquivo]) == 0)
    await transporte.definirFalha(false)
    #expect(await sincronizador.enviarPendentes([arquivo]) == 1)
}

@Test("Outro aparelho baixa o áudio sob demanda e não o reenvia")
func audioBaixadoSobDemanda() async throws {
    let origem = try pastaTemporaria()
    let outro = try pastaTemporaria()
    defer {
        try? FileManager.default.removeItem(at: origem)
        try? FileManager.default.removeItem(at: outro)
    }
    let transporte = TransporteDeAudioEmMemoria()
    let noMac = SincronizadorDeAudioNoICloud(
        armazenamento: Armazenamento(raiz: origem),
        transporte: transporte,
        urlDoRegistro: origem.appendingPathComponent("registro.json")
    )
    let armazenamentoDoIPhone = Armazenamento(raiz: outro)
    let noIPhone = SincronizadorDeAudioNoICloud(
        armazenamento: armazenamentoDoIPhone,
        transporte: transporte,
        urlDoRegistro: outro.appendingPathComponent("registro.json")
    )
    let arquivo = try gravacaoDeExemplo(em: Armazenamento(raiz: origem))

    // Antes do envio, o iPhone não tem de onde baixar.
    #expect(try await noIPhone.baixarSeNecessario(arquivo) == false)
    #expect(!SincronizadorDeAudioNoICloud.audioPresente(arquivo, em: armazenamentoDoIPhone))

    #expect(await noMac.enviarPendentes([arquivo]) == 1)
    #expect(try await noIPhone.baixarSeNecessario(arquivo))
    let fontes = SincronizadorDeAudioNoICloud.fontes(de: arquivo, em: armazenamentoDoIPhone)
    #expect(fontes.map(\.lastPathComponent) == [Armazenamento.Nome.mixagem])
    #expect(try AVAudioFile(forReading: fontes[0]).length > 0)

    #expect(await noIPhone.enviarPendentes([arquivo]) == 0)
    #expect(await transporte.envios == 1)
}

@Test("Pasta fora do formato canônico não recebe áudio de fora")
func audioRecusaPastaForaDoPadrao() async throws {
    let raiz = try pastaTemporaria()
    defer { try? FileManager.default.removeItem(at: raiz) }
    let transporte = TransporteDeAudioEmMemoria()
    let sincronizador = SincronizadorDeAudioNoICloud(
        armazenamento: Armazenamento(raiz: raiz),
        transporte: transporte,
        urlDoRegistro: raiz.appendingPathComponent("registro.json")
    )
    let id = ArquivoID()
    try await transporte.enviar(
        id: id.rawValue.uuidString,
        arquivo: try {
            let url = raiz.appendingPathComponent("x.m4a")
            try Data([1, 2, 3]).write(to: url)
            return url
        }()
    )
    let malicioso = Arquivo(id: id, titulo: "x", pastaRelativa: "Gravacoes/../../fora", espaco: EspacoID())
    #expect(try await sincronizador.baixarSeNecessario(malicioso) == false)
    #expect(!FileManager.default.fileExists(
        atPath: raiz.deletingLastPathComponent().appendingPathComponent("fora").path
    ))
    let outraPasta = Arquivo(id: id, titulo: "x", pastaRelativa: "Gravacoes/outra", espaco: EspacoID())
    #expect(try await sincronizador.baixarSeNecessario(outraPasta) == false)
}

@Test("Apagar para sempre remove o áudio do iCloud")
func audioRemovidoDoICloud() async throws {
    let raiz = try pastaTemporaria()
    defer { try? FileManager.default.removeItem(at: raiz) }
    let armazenamento = Armazenamento(raiz: raiz)
    let transporte = TransporteDeAudioEmMemoria()
    let sincronizador = SincronizadorDeAudioNoICloud(
        armazenamento: armazenamento,
        transporte: transporte,
        urlDoRegistro: raiz.appendingPathComponent("registro.json")
    )
    let arquivo = try gravacaoDeExemplo(em: armazenamento, comSistema: false)
    #expect(await sincronizador.enviarPendentes([arquivo]) == 1)

    await sincronizador.remover(arquivo.id)

    #expect(await transporte.audios.isEmpty)
}
