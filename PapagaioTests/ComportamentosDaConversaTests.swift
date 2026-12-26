import Foundation
import PapagaioCore
import Testing
@testable import Papagaio

@MainActor
struct ComportamentosDaConversaTests {
    @Test("As etiquetas normalizam caixa e pontuação e filtram as notas da conversa")
    func etiquetasFiltramNotas() {
        let notas = NotasDoDetalhe(conversa: ArquivoID(), loja: LojaDasNotas(), agora: { 0 })
        let prazo = NotaDaConversa(texto: "Definir data #Prazo, #equipe.", start: 9)
        let vendas = NotaDaConversa(texto: "#VENDAS #vendas #", start: 2)
        let avulsa = NotaDaConversa(texto: "Link https://site.example/#secao", start: 3)
        notas.receber([prazo, vendas, avulsa], lidasNa: notas.geracao)

        #expect(notas.etiquetas == ["equipe", "prazo", "vendas"])
        #expect(notas.visiveis.map(\.id) == [vendas.id, avulsa.id, prazo.id])
        notas.etiqueta = "prazo"
        #expect(notas.visiveis.map(\.id) == [prazo.id])
    }

    @Test("Marcar momento guarda o instante escolhido e deixa o marcador visível sob filtro")
    func marcadorNoInstanteEscolhido() async throws {
        let loja = LojaDasNotas()
        let notas = NotasDoDetalhe(conversa: ArquivoID(), loja: loja, agora: { 40 })
        let etiquetada = NotaDaConversa(texto: "#prazo", start: 4)
        loja.salvas = [etiquetada]
        notas.receber(loja.salvas, lidasNa: notas.geracao)
        notas.etiqueta = "prazo"

        notas.anotar(em: 12)
        notas.marcarMomento()
        await notas.esperarGravacao()

        let marcador = try #require(loja.salvas.first { $0.tipo == .marcador })
        #expect(marcador.start == 12)
        #expect(marcador.texto.isEmpty)
        #expect(notas.visiveis.map(\.id) == [etiquetada.id, marcador.id])
    }

    @Test("A ficha valida o título e guarda os metadados sem editar a conversa ainda")
    func fichaIsolaRascunhoEGuardaMetadados() throws {
        let conversa = Arquivo(
            titulo: "Título original", criadoEm: Date(timeIntervalSince1970: 100),
            pastaRelativa: "", espaco: EspacoID()
        )
        defer { PreferenciasVisuaisDoArquivo.remover(conversa.id) }
        let ficha = FichaDaConversa(conversa, nova: true)
        #expect(ficha.data == conversa.criadoEm)
        #expect(ficha.titulo == conversa.titulo)

        ficha.titulo = "  "
        ficha.entrevistado = " Ana, Bia "
        ficha.entrevistadores = " Caio\nDora "
        ficha.emailDoEntrevistado = " ana@example.com "
        ficha.descricao = " Próximos passos "
        #expect(ficha.guardarMetadados() == nil)
        #expect(PreferenciasVisuaisDoArquivo.metadados(conversa.id) == MetadadosVisuaisDoArquivo())

        ficha.titulo = " Reunião de revisão "
        #expect(ficha.guardarMetadados() == "Reunião de revisão")
        let reaberta = FichaDaConversa(conversa, nova: false)
        #expect(reaberta.entrevistado == "Ana, Bia")
        #expect(reaberta.entrevistadores == "Caio\nDora")
        #expect(reaberta.emailDoEntrevistado == "ana@example.com")
        #expect(reaberta.descricao == "Próximos passos")
        #expect(PreferenciasVisuaisDoArquivo.metadados(conversa.id).participantes == 4)
        #expect(reaberta.titulo == "Título original")
    }

    @Test("O dossiê usa os nomes das vozes na fala nova e na corrigida pela versão antiga")
    func dossieExportaVozesNomeadas() {
        let anterior = Trecho(start: 2, end: 4, texto: "Eu revisei.", speaker: Speaker.eu)
        let atual = Trecho(start: 6, end: 8, texto: "Confirmado.", speaker: Speaker.interlocutor, palavras: [
            Palavra(start: 6, end: 8, texto: "Confirmado.", falanteAcustico: "interlocutor-S1"),
        ])
        let conversa = Arquivo(titulo: "Decisões", pastaRelativa: "", espaco: EspacoID(), trechos: [anterior, atual])
        defer {
            PreferenciasVisuaisDoArquivo.remover(conversa.id)
            FalantePreservadoParaTrecho.limpar(conversa.id)
            TarefasDaConversa.remover(conversa.id)
        }
        FalantePreservadoParaTrecho.definir("eu-S1", para: anterior.id, arquivo: conversa.id)
        NomesDasVozes(conversa: conversa.id, defaults: .standard).renomear("eu-S1", para: "Ana")
        let nomes = NomesDasVozes(conversa: conversa.id, defaults: .standard)
        nomes.recarregar()
        nomes.renomear("interlocutor-S1", para: "Caio")

        let dossie = DossieDaConversa.gerar(arquivo: conversa)
        #expect(dossie.contains("Ana]** Eu revisei."))
        #expect(dossie.contains("Caio]** Confirmado."))
        #expect(!dossie.contains("interlocutor-S1"))
    }

    @Test("Dossiê ignora sugestões de tarefas pendentes e não posta notificação de mudança")
    func dossieIgnoraSugestoesPendentesENaoPostaNotificacao() {
        let resumo = Resumo(
            titulo: "Alinhamento", visaoGeral: "Resumo",
            proximosPassos: [ProximoPasso(descricao: "Sugestão nova", responsavel: nil)]
        )
        let conversa = Arquivo(titulo: "Alinhamento", pastaRelativa: "", espaco: EspacoID(), resumo: resumo)
        defer { TarefasDaConversa.remover(conversa.id) }
        let aceita = TarefaDaConversa(
            titulo: "Tarefa aceita", origem: conversa.titulo, prioridade: .media,
            status: .naoIniciado, responsavel: nil, prazo: nil, sugestaoPendente: false
        )
        let sugestao = TarefaDaConversa(
            titulo: "Sugestão pendente", origem: conversa.titulo, prioridade: .media,
            status: .naoIniciado, responsavel: nil, prazo: nil, sugestaoPendente: true
        )
        TarefasDaConversa.salvar([aceita, sugestao], para: conversa.id)

        var notificacoes = 0
        let observador = NotificationCenter.default.addObserver(
            forName: TarefasDaConversa.mudaram, object: nil, queue: nil
        ) { notificacao in
            if (notificacao.object as? ArquivoID) == conversa.id { notificacoes += 1 }
        }
        defer { NotificationCenter.default.removeObserver(observador) }

        let dossie = DossieDaConversa.gerar(arquivo: conversa)
        #expect(dossie.contains("Tarefa aceita"))
        #expect(!dossie.contains("Sugestão pendente"))
        #expect(!dossie.contains("Sugestão nova"))
        #expect(notificacoes == 0)
    }

    @Test("ModeloDoDetalhe serializa correções concorrentes e a segunda sempre vence")
    func modeloSerializaCorrecoes() async throws {
        let loja = LojaDasNotas()
        let original = Trecho(start: 0, end: 2, texto: "Original", speaker: Speaker.eu)
        let conversa = Arquivo(titulo: "Teste", pastaRelativa: "", espaco: EspacoID(), trechos: [original])
        loja.aberta = conversa
        loja.atrasoPorTexto["Primeira"] = .milliseconds(80)
        loja.atrasoPorTexto["Segunda"] = .milliseconds(10)

        let modelo = ModeloDoDetalhe(loja: loja, conversa: conversa.id)
        await modelo.carregar()

        let primeiraFala = try #require(modelo.transcricao.falas.first)
        modelo.corrigir(primeiraFala)
        modelo.textoEmCorrecao = "Primeira"
        modelo.guardarCorrecao()

        let segundaFala = try #require(modelo.transcricao.falas.first)
        modelo.corrigir(segundaFala)
        modelo.textoEmCorrecao = "Segunda"
        modelo.guardarCorrecao()

        await modelo.esperarCorrecao()
        #expect(loja.trechosSalvos.map(\.texto) == ["Segunda"])
        #expect(modelo.conversa?.trechos.map(\.texto) == ["Segunda"])
        #expect(modelo.transcricao.falas.map(\.texto) == ["Segunda"])
    }

    @Test("ModeloDoDetalhe reverte texto fantasma quando loja.guardar falha")
    func modeloReverteQuandoGuardarFalha() async throws {
        let loja = LojaDasNotas()
        let original = Trecho(start: 0, end: 2, texto: "Certo", speaker: Speaker.eu)
        let conversa = Arquivo(titulo: "Teste", pastaRelativa: "", espaco: EspacoID(), trechos: [original])
        loja.aberta = conversa
        loja.falharAoGuardar = true

        let modelo = ModeloDoDetalhe(loja: loja, conversa: conversa.id)
        await modelo.carregar()
        let fala = try #require(modelo.transcricao.falas.first)
        modelo.corrigir(fala)
        modelo.textoEmCorrecao = "Fantasma"
        modelo.guardarCorrecao()
        await modelo.esperarCorrecao()

        #expect(modelo.conversa?.trechos.map(\.texto) == ["Certo"])
        #expect(modelo.transcricao.falas.map(\.texto) == ["Certo"])
        #expect(loja.ultimoAviso == "A correção não foi guardada".localized)
    }
}

@MainActor
private final class LojaDasNotas: LojaDeConversas {
    let defaults = UserDefaults.standard
    var fonteDeSom: (any FazSom)?
    var gravando = false
    var podeBaixarAudio = false
    var podeCorrigir = true
    var ofertaDeResumo: OfertaDeResumo { .init(explicacao: "") }
    var salvas: [NotaDaConversa] = []
    var aberta: Arquivo?
    var trechosSalvos: [Trecho] = []
    var atrasoPorTexto: [String: Duration] = [:]
    var falharAoGuardar = false
    var ultimoAviso: String?

    func cartao(_ id: ArquivoID) -> CartaoDaConversa? { aberta.map(CartaoDaConversa.init) }
    func podeEditar(_ id: ArquivoID) -> Bool { true }
    func situacao(de cartao: CartaoDaConversa) -> SituacaoDaConversa { .pronta }
    func abrirConversa(_ id: ArquivoID) async throws -> Arquivo? { aberta }
    func fontesDeAudio(_ arquivo: Arquivo) -> [URL] { [] }
    func baixarAudio(de arquivo: Arquivo) async {}
    func reler(_ id: ArquivoID) async {}
    func resumir(_ id: ArquivoID) {}
    func avisar(_ texto: String, simbolo: String, desfazer: (@MainActor () -> Void)?) { ultimoAviso = texto }

    func guardar(_ trechos: [Trecho], de id: ArquivoID) async -> Bool {
        if let chave = trechos.first?.texto, let atraso = atrasoPorTexto[chave] {
            try? await Task.sleep(for: atraso)
        }
        guard !falharAoGuardar else { return false }
        trechosSalvos = trechos
        return true
    }

    func mudarNotas(
        de id: ArquivoID, gravando notas: [NotaDaConversa], apagando: Set<UUID>
    ) async -> [NotaDaConversa]? {
        let removidas = apagando.union(notas.map(\.id))
        salvas = (salvas.filter { !removidas.contains($0.id) } + notas).sorted { $0.start < $1.start }
        return salvas
    }
}
