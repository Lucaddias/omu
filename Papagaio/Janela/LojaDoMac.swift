import Foundation
import Observation
import PapagaioCore

/// A `Biblioteca` do Mac vista pelas telas que são as mesmas do iPhone: a lista, a busca e a conversa.
@MainActor
@Observable
final class LojaDoMac: LojaDeConversas {
    let biblioteca: Biblioteca
    let gravador: GravadorViewModel
    let avisos: Avisos
    private(set) var tarefasAbertas = 0
    /// Tudo o que Apagadas mostra, menos as reuniões ignoradas.
    private(set) var apagadas = 0

    private struct ChaveDoCartao: Equatable {
        let revisao: Int
        let carga: Int
    }

    private struct ChaveDaListaDeCartoes: Equatable {
        let lista: Int
        let carga: Int
        let revisoes: Int
    }

    @ObservationIgnored weak var fonteDeSom: (any FazSom)?
    /// Cartões já montados. Indexado por revisão/carga para não comparar `Arquivo == Arquivo` inteiro.
    @ObservationIgnored private var montados: [ArquivoID: (chave: ChaveDoCartao, cartao: CartaoDaConversa)] = [:]
    @ObservationIgnored private var cacheDeCartoes: (chave: ChaveDaListaDeCartoes, valor: [CartaoDaConversa])?
    @ObservationIgnored private(set) var montagensDeCartoes = 0
    @ObservationIgnored private(set) var recalculosDaListaDeCartoes = 0

    init(biblioteca: Biblioteca, gravador: GravadorViewModel, avisos: Avisos) {
        self.biblioteca = biblioteca
        self.gravador = gravador
        self.avisos = avisos
    }

    var defaults: UserDefaults { .standard }
    var gravando: Bool { gravador.gravando }

    func atualizarTarefasAbertas() {
        tarefasAbertas = biblioteca.arquivos.reduce(0) { quantidade, conversa in
            let guardadas = TarefasDaConversa.guardadas(conversa.id) ?? []
            return quantidade + guardadas.count { !$0.pendenteDeRevisao && $0.status != .concluida }
        }
    }

    func atualizarApagadas() {
        let espaco = biblioteca.espaco
        apagadas = biblioteca.arquivosNaLixeira.count
            + LixeiraDePastas.itens(no: espaco).count
            + LixeiraDeMidia.itens(no: espaco).count
            + LixeiraDeTarefas.itens(no: espaco).count
    }

    /// O motor não diz a porcentagem: ela sai do tempo que passou sobre o que costuma levar neste Mac.
    func andamento(de id: ArquivoID) -> AndamentoEstimado? {
        biblioteca.arquivo(id: id.rawValue).flatMap(biblioteca.progresso(de:)).map { .init(inicio: $0.inicio, estimativa: $0.estimativa) }
    }

    // MARK: - Leitura

    /// Na ordem em que entraram na biblioteca, como no iPhone.
    var cartoes: [CartaoDaConversa] {
        let arquivos = biblioteca.arquivos
        _ = biblioteca.revisoes
        let chave = ChaveDaListaDeCartoes(
            lista: biblioteca.geracaoDaLista,
            carga: biblioteca.geracaoDeCarga,
            revisoes: biblioteca.geracaoDeRevisoes
        )
        if let cacheDeCartoes, cacheDeCartoes.chave == chave {
            return cacheDeCartoes.valor
        }
        let resultado = arquivos.map(cartao(de:)).sorted { $0.entradaNaBiblioteca > $1.entradaNaBiblioteca }
        if montados.count > max(arquivos.count * 2, 64) {
            let vivos = Set(arquivos.map(\.id))
            montados = montados.filter { vivos.contains($0.key) }
        }
        cacheDeCartoes = (chave, resultado)
        recalculosDaListaDeCartoes += 1
        return resultado
    }

    func cartao(de arquivo: Arquivo) -> CartaoDaConversa {
        let chave = ChaveDoCartao(
            revisao: biblioteca.revisao(de: arquivo.id.rawValue),
            carga: biblioteca.geracaoDeCarga
        )
        if let pronto = montados[arquivo.id], pronto.chave == chave { return pronto.cartao }
        let novo = CartaoDaConversa(arquivo)
        montados[arquivo.id] = (chave, novo)
        montagensDeCartoes += 1
        return novo
    }

    func cartao(_ id: ArquivoID) -> CartaoDaConversa? {
        biblioteca.arquivo(id: id.rawValue).map(cartao(de:))
    }

    func participantesDaFicha(_ id: ArquivoID) -> [String] {
        let ficha = PreferenciasVisuaisDoArquivo.metadados(id)
        return nomesDePessoas(ficha.entrevistado) + nomesDePessoas(ficha.entrevistadores)
    }

    func podeEditar(_ id: ArquivoID) -> Bool { true }

    func situacao(de cartao: CartaoDaConversa) -> SituacaoDaConversa {
        #if DEBUG
        if Demonstracao.ativa, let simulada = Demonstracao.situacaoSimulada(para: cartao, em: cartoes) {
            return simulada
        }
        #endif
        guard let arquivo = biblioteca.arquivo(id: cartao.id.rawValue) else { return .pronta }
        return switch biblioteca.estado(de: arquivo) {
        case .prontoParaTranscrever: arquivo.semAudio ? .pronta : .esperando
        case .naFila: .trabalhando(.naFila)
        case let .processando(fase): .trabalhando(FaseDoProcessamento(fase))
        case .transcrito: .semResumo
        case let .resumoAdiado(motivo): .resumoAdiado(motivo)
        case .transcritoEResumido: .pronta
        case let .falhou(motivo):
            .falhou(cartao.temTranscricao ? .resumo(motivo.localized) : .outra(motivo.localized))
        }
    }

    func abrirConversa(_ id: ArquivoID) async throws -> Arquivo? {
        guard var arquivo = try await biblioteca.buscarArquivoCompleto(id: id.rawValue) else { return nil }
        arquivo.trechos = CorrecaoDaFala.comVozes(arquivo.trechos) { FalantePreservadoParaTrecho.obter(para: $0, arquivo: id) }
        return arquivo
    }

    func buscar(_ termo: String) async throws -> [AchadoDaBusca] {
        let conversas = biblioteca.arquivos
        let achados = await Task.detached { BuscaDeConversas.buscar(termo: termo, em: conversas) }.value
        // Quem lembra da pessoa, da pasta ou do dia também acha: são coisas que só o Mac guarda.
        let jaAchadas = Set(achados.map(\.id))
        let pelaFicha = conversas.lazy
            .filter { !jaAchadas.contains($0.id) && BuscaPelaFicha.casa($0, termo: termo) }
            .map { AchadoDaBusca(cartao: self.cartao(de: $0), origem: .titulo, texto: "") }
        return achados + pelaFicha
    }

    // MARK: - Áudio

    func fontesDeAudio(_ arquivo: Arquivo) -> [URL] {
        guard !arquivo.semAudio else { return [] }
        return [biblioteca.audio(de: arquivo), biblioteca.audioSecundario(de: arquivo)]
            .compactMap(\.self)
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    func porqueSemAudio(_ id: ArquivoID) -> String {
        LixeiraDeMidia.itens(no: biblioteca.espaco).contains { $0.arquivoID == id && $0.daGravacao }
            ? "O áudio foi apagado. Dá para trazer de volta em Apagadas.".localized
            : "O áudio não abre neste Mac. O texto e as notas continuam aqui.".localized
    }

    var podeBaixarAudio: Bool { biblioteca.levaAudioAoICloud }

    func podeBaixarAudio(de id: ArquivoID) -> Bool {
        biblioteca.levaAudioAoICloud
            && !LixeiraDeMidia.itens(no: biblioteca.espaco).contains { $0.arquivoID == id && $0.daGravacao }
    }

    func baixarAudio(de arquivo: Arquivo) async {
        await biblioteca.baixarAudioDoICloudSeNecessario(arquivo)
    }

    // MARK: - Mudanças

    func mudarNotas(
        de id: ArquivoID, gravando notas: [NotaDaConversa], apagando: Set<UUID>
    ) async -> [NotaDaConversa]? {
        let salvas = await biblioteca.mudarNotas(de: id, gravando: notas, apagando: apagando)
        if salvas == nil { avisos.erro("A nota não foi salva. Copie o texto e tente de novo.".localized) }
        return salvas
    }

    func reler(_ id: ArquivoID) async {}

    var podeCorrigir: Bool { true }

    func guardar(_ trechos: [Trecho], de id: ArquivoID) async -> Bool {
        await biblioteca.atualizarTrechos(trechos, deID: id)
    }

    func resumir(_ id: ArquivoID) {
        guard let arquivo = biblioteca.arquivo(id: id.rawValue) else { return }
        biblioteca.enfileirarNovoResumo(arquivo)
    }

    func transcrever(_ id: ArquivoID) {
        guard let arquivo = biblioteca.arquivo(id: id.rawValue) else { return }
        if arquivo.trechos.isEmpty {
            biblioteca.enfileirarProcessamento(arquivo)
        } else {
            biblioteca.reprocessar(arquivo)
        }
    }

    var ofertaDeResumo: OfertaDeResumo {
        guard biblioteca.modoDeResumo == .nuvemPrivada else {
            return OfertaDeResumo(
                explicacao: "Visão geral, próximos passos e temas, a partir da transcrição. É feito neste Mac: nada sai daqui.".localized
            )
        }
        var oferta = OfertaDeResumo(
            explicacao: "Visão geral, próximos passos e temas, a partir da transcrição. O texto vai para a nuvem privada da Apple, sem o áudio.".localized
        )
        if NuvemPrivada.disponibilidade != .disponivel {
            oferta.impedimento = .init(texto: NuvemPrivada.disponibilidade.mensagem.localized, simbolo: "icloud.slash")
        }
        return oferta
    }

    func avisar(_ texto: String, simbolo: String, desfazer: (@MainActor () -> Void)?) {
        avisos.mostrar(
            texto, simbolo: simbolo,
            acao: desfazer.map { .init(titulo: "Desfazer".localized, executar: $0) }
        )
    }

    // MARK: - Lista

    /// Apagar não pergunta: dá para voltar na hora, e depois pela lixeira.
    func apagar(_ ids: [ArquivoID]) {
        let conversas = ids.compactMap { biblioteca.arquivo(id: $0.rawValue) }
        guard !conversas.isEmpty else { return }
        Task {
            var apagadas: [Arquivo] = []
            for conversa in conversas where await biblioteca.moverParaLixeira(conversa) { apagadas.append(conversa) }
            guard !apagadas.isEmpty else { return }
            let texto = apagadas.count == 1
                ? "Conversa apagada".localized
                : "%d conversas apagadas".localized(apagadas.count)
            avisar(texto, simbolo: "trash.fill") { [self] in
                Task {
                    for conversa in apagadas {
                        guard let naLixeira = biblioteca.arquivosNaLixeira.first(where: { $0.id == conversa.id })
                        else { continue }
                        await biblioteca.restaurarDaLixeira(naLixeira)
                    }
                }
            }
        }
    }
}
