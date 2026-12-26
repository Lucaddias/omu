import Foundation
import PapagaioCore
import Testing
@testable import Papagaio

@MainActor
struct AmbienteDoMacTests {
    /// O app montado como na abertura, com um gravador de mentira e sem nenhum serviço de fora.
    private func montado(automatico: Bool = false) async throws -> (ambiente: AmbienteDoMac, raiz: URL) {
        let raiz = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: raiz, withIntermediateDirectories: true)
        let armazenamento = Armazenamento(raiz: raiz)
        let container = try SwiftDataRepository.containerLocal(nome: UUID().uuidString, emMemoria: true)
        let biblioteca = Biblioteca(
            armazenamento: armazenamento, repositorio: SwiftDataRepository(modelContainer: container), espaco: EspacoID(), motor: .whisper
        )
        let gravador = GravadorViewModel(armazenamento: armazenamento)
        gravador.criarSessao = { SessaoSimulada(armazenamento: $0) }
        let defaults = try #require(UserDefaults(suiteName: "AmbienteDoMac-\(UUID().uuidString)"))
        let ambiente = AmbienteDoMac(gravador: gravador, defaults: defaults)
        ambiente.processamentoAutomatico = automatico
        await ambiente.montar(
            biblioteca: biblioteca, agenda: nil, politica: PoliticaDeInicializacaoExterna(ambiente: ["PAPAGAIO_TEST_MODE": "1"])
        )
        return (ambiente, raiz)
    }

    private func gravarUmPouco(_ ambiente: AmbienteDoMac) async throws {
        await ambiente.alternarGravacao()
        #expect(ambiente.gravador.gravando)
        #expect(ambiente.navegacao.gravacaoAberta)
        try await Task.sleep(for: .milliseconds(120))
        await ambiente.alternarGravacao()
    }

    private func reuniao(_ titulo: String) -> ReuniaoPendenteCalendar {
        ReuniaoPendenteCalendar(id: UUID().uuidString, titulo: titulo, dataHora: .now, participantes: ["Ana"], descricao: nil, idExterno: "x")
    }

    @Test("Concluir abre a conversa nova, na pasta em que a pessoa estava, com a ficha dela")
    func concluirAbreAConversa() async throws {
        let (ambiente, raiz) = try await montado()
        defer { try? FileManager.default.removeItem(at: raiz) }
        let pasta = "Teste \(UUID().uuidString.prefix(8))"
        #expect(ambiente.pastas?.criar(pasta) == true)
        defer { UserDefaults.standard.set(PreferenciasVisuaisDoArquivo.pastas().filter { $0 != pasta }, forKey: "pastasDaBiblioteca") }
        ambiente.navegacao.lugar = .pasta(pasta)

        try await gravarUmPouco(ambiente)

        let conversa = try #require(ambiente.biblioteca?.arquivos.first)
        defer { PreferenciasVisuaisDoArquivo.remover(conversa.id) }
        #expect(ambiente.biblioteca?.arquivos.count == 1)
        #expect(ambiente.navegacao.aberta == conversa.id)
        #expect(!ambiente.navegacao.gravacaoAberta)
        #expect(ambiente.pastas?.pasta(de: conversa.id) == pasta)
        #expect(ambiente.ficha?.conversa.id == conversa.id)
        let audio = try #require(ambiente.biblioteca?.audio(de: conversa))
        #expect(FileManager.default.fileExists(atPath: audio.path))
    }

    @Test("Com a transcrição automática, a ficha espera o texto ficar pronto")
    func fichaEsperaOTexto() async throws {
        let (ambiente, raiz) = try await montado(automatico: true)
        defer { try? FileManager.default.removeItem(at: raiz) }
        try await gravarUmPouco(ambiente)
        #expect(ambiente.biblioteca?.arquivos.count == 1)
        #expect(ambiente.ficha == nil)
    }

    @Test("A reunião que não deu para vincular vira conversa com o título dela, e a próxima gravação não o herda")
    func reuniaoSemVinculo() async throws {
        let (ambiente, raiz) = try await montado()
        defer { try? FileManager.default.removeItem(at: raiz) }

        await ambiente.gravar(reuniao("Planejamento"))
        #expect(ambiente.gravador.gravando)
        try await Task.sleep(for: .milliseconds(120))
        await ambiente.alternarGravacao()
        #expect(ambiente.biblioteca?.arquivos.map(\.titulo) == ["Planejamento"])
        #expect(!ambiente.navegacao.gravacaoAberta)

        try await gravarUmPouco(ambiente)
        #expect(ambiente.biblioteca?.arquivos.count == 2)
        #expect(ambiente.biblioteca?.arquivos.filter { $0.titulo == "Planejamento" }.count == 1)
    }

    @Test("Descartar volta à conversa que estava aberta, sem criar outra nem levar a reunião adiante")
    func descartarVoltaAoQueEstavaAberto() async throws {
        let (ambiente, raiz) = try await montado()
        defer { try? FileManager.default.removeItem(at: raiz) }
        try await gravarUmPouco(ambiente)
        let anterior = try #require(ambiente.navegacao.aberta)

        await ambiente.gravar(reuniao("Cancelada"))
        #expect(ambiente.navegacao.selecao.isEmpty)
        await ambiente.gravador.cancelar()
        #expect(!ambiente.navegacao.gravacaoAberta)
        #expect(ambiente.navegacao.aberta == anterior)
        #expect(ambiente.biblioteca?.arquivos.count == 1)

        try await gravarUmPouco(ambiente)
        #expect(ambiente.biblioteca?.arquivos.contains { $0.titulo == "Cancelada" } == false)
    }

    @Test("Concluir duas vezes seguidas guarda uma conversa só")
    func concluirDuasVezes() async throws {
        let (ambiente, raiz) = try await montado()
        defer { try? FileManager.default.removeItem(at: raiz) }
        await ambiente.alternarGravacao()
        try await Task.sleep(for: .milliseconds(120))
        async let primeira: Void = ambiente.concluirGravacao()
        async let segunda: Void = ambiente.concluirGravacao()
        _ = await (primeira, segunda)
        #expect(!ambiente.gravador.gravando)
        #expect(!ambiente.gravador.finalizando)
        #expect(ambiente.biblioteca?.arquivos.count == 1)
    }

    @Test("Gravação curta de reunião limpa o contexto e importação não o consome")
    func reuniaoCurtaEImportacao() async throws {
        let (ambiente, raiz) = try await montado()
        defer { try? FileManager.default.removeItem(at: raiz) }
        ambiente.gravador.criarSessao = { SessaoCurta(armazenamento: $0) }

        await ambiente.gravar(reuniao("Curta"))
        #expect(ambiente.gravador.gravando)
        await ambiente.concluirGravacao()
        #expect(ambiente.biblioteca?.arquivos.isEmpty == true)

        ambiente.gravador.criarSessao = { SessaoSimulada(armazenamento: $0) }
        try await gravarUmPouco(ambiente)
        #expect(ambiente.biblioteca?.arquivos.count == 1)
        #expect(ambiente.biblioteca?.arquivos.first?.titulo != "Curta")

        // Importação (com data original) não pode consumir a reunião em gravação.
        await ambiente.gravar(reuniao("Ativa"))
        await ambiente.gravador.aoProduzirAudio?(
            "Importado", Armazenamento.caminhoRelativo(id: UUID()), 10, [], Date(timeIntervalSince1970: 500), nil
        )
        #expect(ambiente.biblioteca?.arquivos.contains { $0.titulo == "Importado" } == true)
        #expect(ambiente.biblioteca?.arquivos.contains { $0.titulo == "Ativa" } == false)
        try await Task.sleep(for: .milliseconds(120))
        await ambiente.concluirGravacao()
        #expect(ambiente.biblioteca?.arquivos.contains { $0.titulo == "Ativa" } == true)
    }

    @Test("Reunião do Calendar criada abre a conversa e entra na pasta atual")
    func reuniaoCriadaChamaReceber() async throws {
        let raiz = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: raiz, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: raiz) }
        let armazenamento = Armazenamento(raiz: raiz)
        let container = try SwiftDataRepository.containerLocal(nome: UUID().uuidString, emMemoria: true)
        let biblioteca = Biblioteca(
            armazenamento: armazenamento, repositorio: SwiftDataRepository(modelContainer: container),
            espaco: EspacoID(), motor: .whisper
        )
        let gravador = GravadorViewModel(armazenamento: armazenamento)
        gravador.criarSessao = { SessaoSimulada(armazenamento: $0) }
        let defaults = try #require(UserDefaults(suiteName: "AmbienteReuniao-\(UUID().uuidString)"))
        let agenda = GoogleCalendarViewModel(defaults: defaults)
        let ambiente = AmbienteDoMac(gravador: gravador, defaults: defaults)
        ambiente.processamentoAutomatico = false
        await ambiente.montar(
            biblioteca: biblioteca, agenda: agenda,
            politica: PoliticaDeInicializacaoExterna(ambiente: ["PAPAGAIO_TEST_MODE": "1"])
        )

        let pasta = "PastaReuniao-\(UUID().uuidString.prefix(8))"
        #expect(ambiente.pastas?.criar(pasta) == true)
        defer {
            if let id = ambiente.biblioteca?.arquivos.first?.id { PreferenciasVisuaisDoArquivo.remover(id) }
            UserDefaults.standard.set(
                PreferenciasVisuaisDoArquivo.pastas().filter { $0 != pasta }, forKey: "pastasDaBiblioteca"
            )
        }
        ambiente.navegacao.lugar = .pasta(pasta)
        let evento = ReuniaoPendenteCalendar(
            id: "ev-1", titulo: "Alinhamento", dataHora: .now, participantes: ["Ana"],
            descricao: "Pauta", idExterno: "google-calendar-api:ev-1"
        )
        await ambiente.gravar(evento)
        try await Task.sleep(for: .milliseconds(120))
        await ambiente.concluirGravacao()

        let criada = try #require(ambiente.biblioteca?.arquivos.first)
        #expect(criada.idExterno == evento.idExterno)
        #expect(ambiente.navegacao.aberta == criada.id)
        #expect(ambiente.pastas?.pasta(de: criada.id) == pasta)
        #expect(ambiente.ficha?.conversa.id == criada.id)
    }

    @Test("Trocar de espaço durante o salvamento grava no espaço capturado, enfileira e não vaza na tela")
    func gravacaoMantemEspacoCapturado() async throws {
        let raiz = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: raiz, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: raiz) }
        let armazenamento = Armazenamento(raiz: raiz)
        let container = try SwiftDataRepository.containerLocal(nome: UUID().uuidString, emMemoria: true)
        let repositorio = SwiftDataRepository(modelContainer: container)
        let espacoA = EspacoID()
        let espacoB = EspacoID()
        let equipeA = EquipeDisponivel(
            id: "eq-\(UUID().uuidString.prefix(6))", nome: "Equipe A", papel: "Administrador",
            quantidadeDeMembros: 1, espacoID: espacoA.rawValue.uuidString,
            zonaCloudKit: "equipe.a", bancoCloudKit: BancoCloudKitDaEquipe.privado.rawValue
        )
        let filaURL = raiz.appendingPathComponent("CloudKit/fila-pendente.json")
        let filaCK = FilaPersistenteCloudKit(url: filaURL)
        let sincronizador = SincronizadorDaBibliotecaCloudKit(transporte: TransporteCloudKitSimulado())
        let biblioteca = Biblioteca(
            armazenamento: armazenamento, repositorio: repositorio, espaco: espacoA,
            sincronizadorCloudKit: sincronizador, filaCloudKit: filaCK, motor: .whisper
        )
        await biblioteca.usarEspaco(espacoA, equipeCloudKit: equipeA)
        let sessao = SessaoComPausaAoParar(armazenamento: armazenamento)
        let gravador = GravadorViewModel(armazenamento: armazenamento)
        gravador.criarSessao = { _ in sessao }
        let defaults = try #require(UserDefaults(suiteName: "AmbienteEspaco-\(UUID().uuidString)"))
        let ambiente = AmbienteDoMac(gravador: gravador, defaults: defaults)
        ambiente.processamentoAutomatico = true
        await ambiente.montar(
            biblioteca: biblioteca, agenda: nil, politica: PoliticaDeInicializacaoExterna(ambiente: ["PAPAGAIO_TEST_MODE": "1"])
        )

        await ambiente.alternarGravacao()
        let conclusao = Task { await ambiente.concluirGravacao() }
        while !sessao.parouAguardando { try await Task.sleep(for: .milliseconds(10)) }
        await biblioteca.usarEspaco(espacoB)
        sessao.liberarParada()
        await conclusao.value

        #expect(biblioteca.arquivos.isEmpty)
        #expect(ambiente.navegacao.aberta == nil)
        let salvasEmA = try await repositorio.listarParaBiblioteca(espaco: espacoA)
        let salva = try #require(salvasEmA.first)
        defer { PreferenciasVisuaisDoArquivo.remover(salva.id) }
        #expect(salvasEmA.count == 1)
        let operacoes = try await filaCK.operacoesPendentes()
        #expect(operacoes.contains { $0.equipe.id == equipeA.id && $0.arquivoID == salva.id })
        let filaLocal = FilaDeProcessamentoPersistida(
            url: raiz.appendingPathComponent("Processamento/fila-pendente.json")
        )
        #expect(filaLocal.pendentes(do: espacoA).contains { $0.id == salva.id.rawValue })
    }

    @Test("Falha ao salvar a conversa exibe aviso de erro dizendo que o áudio continua no Mac")
    func falhaAoSalvarAvisa() async throws {
        struct FalhaAoSalvar: Error {}
        let raiz = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: raiz, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: raiz) }
        let armazenamento = Armazenamento(raiz: raiz)
        let container = try SwiftDataRepository.containerLocal(nome: UUID().uuidString, emMemoria: true)
        let biblioteca = Biblioteca(
            armazenamento: armazenamento, repositorio: SwiftDataRepository(modelContainer: container),
            espaco: EspacoID(), salvarArquivo: { _ in throw FalhaAoSalvar() }, motor: .whisper
        )
        let gravador = GravadorViewModel(armazenamento: armazenamento)
        gravador.criarSessao = { SessaoSimulada(armazenamento: $0) }
        let defaults = try #require(UserDefaults(suiteName: "AmbienteFalha-\(UUID().uuidString)"))
        let ambiente = AmbienteDoMac(gravador: gravador, defaults: defaults)
        ambiente.processamentoAutomatico = false
        await ambiente.montar(
            biblioteca: biblioteca, agenda: nil, politica: PoliticaDeInicializacaoExterna(ambiente: ["PAPAGAIO_TEST_MODE": "1"])
        )

        try await gravarUmPouco(ambiente)

        #expect(ambiente.biblioteca?.arquivos.isEmpty == true)
        #expect(ambiente.avisos.atual?.tom == .erro)
        #expect(ambiente.avisos.atual?.texto.contains("áudio") == true)
    }

    @Test("Gravar outra reunião durante uma gravação em curso é ignorado")
    func gravarReuniaoDuranteGravacaoIgnorada() async throws {
        let (ambiente, raiz) = try await montado()
        defer { try? FileManager.default.removeItem(at: raiz) }
        await ambiente.gravar(reuniao("Primeira"))
        await ambiente.gravar(reuniao("Segunda"))
        try await Task.sleep(for: .milliseconds(120))
        await ambiente.concluirGravacao()

        #expect(ambiente.biblioteca?.arquivos.map(\.titulo) == ["Primeira"])
    }

    @Test("Corrigir a transcrição grava no banco; conversa que não existe mais diz que não gravou")
    func guardarCorrecao() async throws {
        let (ambiente, raiz) = try await montado()
        defer { try? FileManager.default.removeItem(at: raiz) }
        try await gravarUmPouco(ambiente)
        let loja = try #require(ambiente.loja), id = try #require(ambiente.navegacao.aberta)
        let trechos = [Trecho(start: 0, end: 2, texto: "corrigido", speaker: Speaker.eu)]

        #expect(await loja.guardar(trechos, de: id))
        #expect(try await loja.biblioteca.buscarArquivoCompleto(id: id.rawValue)?.trechos.map(\.texto) == ["corrigido"])
        #expect(await loja.guardar(trechos, de: ArquivoID()) == false)
    }

    @Test("Uma nota que não foi salva avisa a pessoa")
    func notaNaoSalvaAvisa() async throws {
        let (ambiente, raiz) = try await montado()
        defer { try? FileManager.default.removeItem(at: raiz) }
        let loja = try #require(ambiente.loja)
        #expect(await loja.mudarNotas(de: ArquivoID(), gravando: [NotaDaConversa(texto: "Prazo", start: 1)], apagando: []) == nil)
        #expect(ambiente.avisos.atual?.tom == .erro)
    }

    @Test("LojaDoMac.guardar após troca de espaço salva no banco e enfileira na equipe original")
    func guardarCorrecaoAposTrocaDeEspaco() async throws {
        let raiz = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: raiz, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: raiz) }
        let armazenamento = Armazenamento(raiz: raiz)
        let container = try SwiftDataRepository.containerLocal(nome: UUID().uuidString, emMemoria: true)
        let repositorio = SwiftDataRepository(modelContainer: container)
        let espacoA = EspacoID()
        let espacoB = EspacoID()
        let equipeA = EquipeDisponivel(
            id: "eq-correcao-\(UUID().uuidString.prefix(6))", nome: "Equipe A", papel: "Administrador",
            quantidadeDeMembros: 1, espacoID: espacoA.rawValue.uuidString,
            zonaCloudKit: "equipe.correcao", bancoCloudKit: BancoCloudKitDaEquipe.privado.rawValue
        )
        let filaCK = FilaPersistenteCloudKit(url: raiz.appendingPathComponent("CloudKit/fila-pendente.json"))
        let sincronizador = SincronizadorDaBibliotecaCloudKit(transporte: TransporteCloudKitSimulado())
        let biblioteca = Biblioteca(
            armazenamento: armazenamento, repositorio: repositorio, espaco: espacoA,
            sincronizadorCloudKit: sincronizador, filaCloudKit: filaCK, motor: .whisper
        )
        await biblioteca.usarEspaco(espacoA, equipeCloudKit: equipeA)
        let gravador = GravadorViewModel(armazenamento: armazenamento)
        let defaults = try #require(UserDefaults(suiteName: "AmbienteCorrecao-\(UUID().uuidString)"))
        let ambiente = AmbienteDoMac(gravador: gravador, defaults: defaults)
        ambiente.processamentoAutomatico = false
        await ambiente.montar(
            biblioteca: biblioteca, agenda: nil, politica: PoliticaDeInicializacaoExterna(ambiente: ["PAPAGAIO_TEST_MODE": "1"])
        )

        let salva = try #require(await biblioteca.registrar(
            titulo: "Conversa A", pastaRelativa: "", duracao: 5
        ))
        await biblioteca.usarEspaco(espacoB)
        let loja = try #require(ambiente.loja)
        let novos = [Trecho(start: 0, end: 5, texto: "Editado fora", speaker: Speaker.eu)]

        #expect(await loja.guardar(novos, de: salva.id))
        let lida = try await repositorio.buscarCompleto(id: salva.id)
        #expect(lida?.trechos.map(\.texto) == ["Editado fora"])
        #expect(biblioteca.arquivos.isEmpty)
        let pendentes = try await filaCK.operacoesPendentes()
        #expect(pendentes.contains { $0.equipe.id == equipeA.id && $0.arquivoID == salva.id })
    }

    @Test("Exportação a partir de preview sem palavras preserva falantes e nomes de Quem é quem")
    func exportacaoPreservaFalantesEQuemEQuem() async throws {
        let (ambiente, raiz) = try await montado()
        defer { try? FileManager.default.removeItem(at: raiz) }
        let biblioteca = try #require(ambiente.biblioteca)
        let pasta = "Exp-\(UUID().uuidString.prefix(8))"
        #expect(ambiente.pastas?.criar(pasta) == true)

        let registrada = try #require(await biblioteca.registrar(
            titulo: "Reunião exportada", pastaRelativa: "", duracao: 10
        ))
        defer {
            PreferenciasVisuaisDoArquivo.remover(registrada.id)
            FalantePreservadoParaTrecho.limpar(registrada.id)
            TarefasDaConversa.remover(registrada.id)
            UserDefaults.standard.set(
                PreferenciasVisuaisDoArquivo.pastas().filter { $0 != pasta }, forKey: "pastasDaBiblioteca"
            )
        }
        let trecho = Trecho(start: 0, end: 5, texto: "Combinado.", speaker: Speaker.interlocutor, palavras: [
            Palavra(start: 0, end: 5, texto: "Combinado.", falanteAcustico: "interlocutor-S1"),
        ])
        #expect(await biblioteca.atualizarTrechos([trecho], deID: registrada.id))
        PreferenciasVisuaisDoArquivo.definirPasta(pasta, para: registrada.id)
        let vozes = NomesDasVozes(conversa: registrada.id, defaults: .standard)
        vozes.recarregar()
        vozes.renomear("interlocutor-S1", para: "Beatriz")

        // Recarrega para que `biblioteca.arquivos` contenha o preview sem `palavras`.
        await biblioteca.carregar()
        let preview = try #require(biblioteca.arquivos.first { $0.id == registrada.id })
        #expect(preview.trechos.first?.palavras.isEmpty == true)

        let completo = await ExportacaoDaConversa.completo(preview, de: biblioteca)
        #expect(DossieDaConversa.gerar(arquivo: completo).contains("Beatriz]** Combinado."))

        let urlPasta = try await PastasDaBiblioteca.pacote(pasta, biblioteca: biblioteca)
        defer { DossieDaConversa.descartarPastaTemporaria(urlPasta) }
        let subpastas = try FileManager.default.contentsOfDirectory(at: urlPasta, includingPropertiesForKeys: nil)
        let subpasta = try #require(subpastas.first)
        let md = try #require(
            FileManager.default.contentsOfDirectory(at: subpasta, includingPropertiesForKeys: nil)
                .first { $0.pathExtension == "md" }
        )
        let conteudo = try String(contentsOf: md, encoding: .utf8)
        #expect(conteudo.contains("Beatriz]** Combinado."))
        #expect(!conteudo.contains("interlocutor-S1"))
    }

    @Test("aberturaConcluida só vira true após concluir a abertura inteira")
    func aberturaConcluidaSoMarcaAposConcluir() async throws {
        let (ambiente, raiz) = try await montado()
        defer { try? FileManager.default.removeItem(at: raiz) }

        #expect(ambiente.biblioteca != nil)
        #expect(!ambiente.aberturaConcluida)
        ambiente.marcarAberturaConcluida()
        #expect(ambiente.aberturaConcluida)
    }

    @Test("Observadores do app tratam convites e reabertura da gravação sem ContentView")
    func observadoresSobrevivemAJanelaFechada() async throws {
        let raiz = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: raiz, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: raiz) }
        let armazenamento = Armazenamento(raiz: raiz)
        let container = try SwiftDataRepository.containerLocal(nome: UUID().uuidString, emMemoria: true)
        let repositorio = SwiftDataRepository(modelContainer: container)
        let espacoA = EspacoID()
        let espacoB = EspacoID()
        let equipeB = EquipeDisponivel(
            id: "eq-convite-\(UUID().uuidString.prefix(6))", nome: "Equipe B", papel: "Membro",
            quantidadeDeMembros: 2, espacoID: espacoB.rawValue.uuidString,
            zonaCloudKit: "equipe.convite", bancoCloudKit: BancoCloudKitDaEquipe.compartilhado.rawValue
        )
        let filaCK = FilaPersistenteCloudKit(url: raiz.appendingPathComponent("CloudKit/fila-pendente.json"))
        let sincronizador = SincronizadorDaBibliotecaCloudKit(transporte: TransporteCloudKitSimulado())
        let biblioteca = Biblioteca(
            armazenamento: armazenamento, repositorio: repositorio, espaco: espacoA,
            sincronizadorCloudKit: sincronizador, filaCloudKit: filaCK, motor: .whisper
        )
        let gravador = GravadorViewModel(armazenamento: armazenamento)
        gravador.criarSessao = { SessaoSimulada(armazenamento: $0) }
        let suite = "AmbienteObs-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let ambiente = AmbienteDoMac(gravador: gravador, defaults: defaults)
        ambiente.processamentoAutomatico = false
        await ambiente.montar(
            biblioteca: biblioteca, agenda: nil, politica: PoliticaDeInicializacaoExterna(ambiente: ["PAPAGAIO_TEST_MODE": "1"])
        )
        let centro = NotificationCenter()
        ambiente.iniciarObservadoresDoApp(centro: centro, registrarEncerramento: false)
        defer { ambiente.encerrarObservadoresDoApp() }

        centro.post(name: .equipeCloudKitFalhou, object: "Falha simulada")
        try await Task.sleep(for: .milliseconds(50))
        #expect(ambiente.avisos.atual?.tom == .erro)
        ambiente.avisos.dispensar()

        await ambiente.alternarGravacao()
        #expect(ambiente.gravador.gravando)
        ambiente.navegacao.ocultarGravacao()
        centro.post(name: .abrirGravacaoNoApp, object: nil)
        try await Task.sleep(for: .milliseconds(50))
        #expect(ambiente.navegacao.gravacaoAberta)

        centro.post(name: .equipeCloudKitAceita, object: equipeB)
        try await Task.sleep(for: .milliseconds(50))
        #expect(ambiente.avisos.atual?.tom == .erro)
        #expect(biblioteca.espaco == espacoA)
        ambiente.avisos.dispensar()

        await ambiente.concluirGravacao()
        centro.post(name: .equipeCloudKitAceita, object: equipeB)
        try await Task.sleep(for: .milliseconds(120))
        #expect(defaults.string(forKey: "contextoDaConta") == ContextoDaConta.equipe.rawValue)
        #expect(defaults.string(forKey: "equipeAtiva") == equipeB.id)
        #expect(biblioteca.espaco == espacoB)
    }

    @Test("Reconciliação só sinaliza troca para pessoal quando a equipe ativa foi removida e não está bloqueada")
    func reconciliacaoDeEquipesRespeitaEquipeEmUsoEBloqueio() async {
        let equipeA = EquipeDisponivel(
            id: "eq-a", nome: "Equipe A", papel: "Administrador", quantidadeDeMembros: 2,
            espacoID: UUID().uuidString, zonaCloudKit: "zona-a", bancoCloudKit: BancoCloudKitDaEquipe.privado.rawValue
        )
        let equipeB = EquipeDisponivel(
            id: "eq-b", nome: "Equipe B", papel: "Membro", quantidadeDeMembros: 3,
            espacoID: UUID().uuidString, zonaCloudKit: "zona-b", bancoCloudKit: BancoCloudKitDaEquipe.compartilhado.rawValue
        )
        let equipeLocal = EquipeDisponivel(
            id: "eq-local", nome: "Local", papel: "Administrador", quantidadeDeMembros: 1,
            espacoID: UUID().uuidString
        )

        let inativa = await ReconciliacaoDeEquipes.reconciliar(
            equipes: [equipeA, equipeB, equipeLocal],
            equipeEmUsoAtual: { equipeA.id },
            bloqueadaParaTroca: { false },
            foiExcluida: { $0.id == equipeB.id },
            limparLocal: { _ in }
        )
        #expect(inativa.equipesRestantes == [equipeA, equipeLocal])
        #expect(inativa.removidas == [equipeB])
        #expect(inativa.equipeAtivaRemovida == nil)

        let bloqueada = await ReconciliacaoDeEquipes.reconciliar(
            equipes: [equipeA, equipeB, equipeLocal],
            equipeEmUsoAtual: { equipeA.id },
            bloqueadaParaTroca: { true },
            foiExcluida: { $0.id == equipeA.id },
            limparLocal: { _ in }
        )
        #expect(bloqueada.equipesRestantes == [equipeA, equipeB, equipeLocal])
        #expect(bloqueada.removidas.isEmpty)
        #expect(bloqueada.equipeAtivaRemovida == nil)

        let ativa = await ReconciliacaoDeEquipes.reconciliar(
            equipes: [equipeA, equipeB, equipeLocal],
            equipeEmUsoAtual: { equipeA.id },
            bloqueadaParaTroca: { false },
            foiExcluida: { $0.id == equipeA.id },
            limparLocal: { _ in }
        )
        #expect(ativa.equipesRestantes == [equipeB, equipeLocal])
        #expect(ativa.removidas == [equipeA])
        #expect(ativa.equipeAtivaRemovida == equipeA)
    }

    @Test("Caches de cartões e pastas evitam recomputação desnecessária com 300 conversas")
    func cacheDeCartoesEPastasComTrezentasConversas() async throws {
        let raiz = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: raiz, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: raiz) }
        let armazenamento = Armazenamento(raiz: raiz)
        let container = try SwiftDataRepository.containerLocal(nome: UUID().uuidString, emMemoria: true)
        let repositorio = SwiftDataRepository(modelContainer: container)
        let espaco = EspacoID()
        let biblioteca = Biblioteca(
            armazenamento: armazenamento, repositorio: repositorio, espaco: espaco, motor: .whisper
        )
        let gravador = GravadorViewModel(armazenamento: armazenamento)
        let defaults = try #require(UserDefaults(suiteName: "AmbienteCache-\(UUID().uuidString)"))
        let ambiente = AmbienteDoMac(gravador: gravador, defaults: defaults)
        ambiente.processamentoAutomatico = false
        await ambiente.montar(
            biblioteca: biblioteca, agenda: nil, politica: PoliticaDeInicializacaoExterna(ambiente: ["PAPAGAIO_TEST_MODE": "1"])
        )

        let sufixo = UUID().uuidString.prefix(6)
        let nomesPastas = (0..<10).map { "CachePasta-\(sufixo)-\($0)" }
        let criadas = (0..<300).map { indice -> Arquivo in
            Arquivo(
                titulo: "Conversa \(indice)",
                criadoEm: Date(timeIntervalSince1970: 1_700_000_000 + Double(indice)),
                duracao: 10,
                pastaRelativa: "",
                espaco: espaco
            )
        }
        for arquivo in criadas {
            try await repositorio.salvar(arquivo)
        }
        defer {
            for arquivo in criadas { PreferenciasVisuaisDoArquivo.remover(arquivo.id) }
            let atuais = PreferenciasVisuaisDoArquivo.pastas().filter { !nomesPastas.contains($0) }
            UserDefaults.standard.set(atuais, forKey: "pastasDaBiblioteca")
        }
        for (indice, arquivo) in criadas.enumerated() {
            PreferenciasVisuaisDoArquivo.definirPasta(nomesPastas[indice % nomesPastas.count], para: arquivo.id)
            if indice < 15 { PreferenciasVisuaisDoArquivo.definirFavorito(true, para: arquivo.id) }
        }
        await biblioteca.carregar()

        let loja = try #require(ambiente.loja)
        let pastas = try #require(ambiente.pastas)
        let baseRecalculos = loja.recalculosDaListaDeCartoes
        let baseMontagens = loja.montagensDeCartoes

        let primeiraLista = loja.cartoes
        let segundaLista = loja.cartoes
        #expect(primeiraLista.count == 300)
        #expect(segundaLista.count == 300)
        #expect(loja.recalculosDaListaDeCartoes - baseRecalculos == 1)
        #expect(loja.montagensDeCartoes - baseMontagens == 300)

        let alvo = try #require(biblioteca.arquivos.first { $0.id == criadas[0].id })
        await biblioteca.renomear(alvo, para: "Renomeada")
        let terceiraLista = loja.cartoes
        #expect(terceiraLista.first { $0.id == alvo.id }?.titulo == "Renomeada")
        #expect(loja.recalculosDaListaDeCartoes - baseRecalculos == 2)
        #expect(loja.montagensDeCartoes - baseMontagens == 301)

        pastas.reler()
        let baseContagem = pastas.recalculosDeContagem
        for nome in nomesPastas {
            #expect(pastas.quantidade(em: nome) == 30)
        }
        #expect(pastas.quantidadeDeFavoritas == 15)
        #expect(pastas.recalculosDeContagem - baseContagem == 1)

        pastas.mover([criadas[0].id], para: nomesPastas[1])
        #expect(pastas.quantidade(em: nomesPastas[0]) == 29)
        #expect(pastas.quantidade(em: nomesPastas[1]) == 31)
        #expect(pastas.recalculosDeContagem - baseContagem == 2)
    }
}

@MainActor
private final class SessaoCurta: SessaoDeGravacaoDoMac {
    let id = UUID()
    let tempoDecorrido: TimeInterval = 0
    let interrompida = false
    let nivelNoMicrofone: Float = 0
    let nivelNoSistema: Float = 0
    var idiomaDaPrevia = Locale.current
    var aoTranscreverAoVivo: (@MainActor @Sendable (String) -> Void)?
    private let armazenamento: Armazenamento
    init(armazenamento: Armazenamento) { self.armazenamento = armazenamento }
    func iniciar() async throws {}
    func pausar() async {}
    func continuar() async {}
    func descartar() async {}
    func parar() async -> SessaoGravacao.Resultado {
        SessaoGravacao.Resultado(
            id: id, pastaRelativa: Armazenamento.caminhoRelativo(id: id), duracao: 0,
            capturouAudioDoSistema: false, bytesMixagem: 0, avisos: []
        )
    }
}

@MainActor
private final class SessaoComPausaAoParar: SessaoDeGravacaoDoMac {
    let id = UUID()
    let tempoDecorrido: TimeInterval = 2
    let interrompida = false
    let nivelNoMicrofone: Float = 0
    let nivelNoSistema: Float = 0
    var idiomaDaPrevia = Locale.current
    var aoTranscreverAoVivo: (@MainActor @Sendable (String) -> Void)?
    private(set) var parouAguardando = false
    private var continuacao: CheckedContinuation<Void, Never>?
    private let armazenamento: Armazenamento
    init(armazenamento: Armazenamento) { self.armazenamento = armazenamento }
    func iniciar() async throws {}
    func pausar() async {}
    func continuar() async {}
    func descartar() async {}
    func liberarParada() {
        continuacao?.resume()
        continuacao = nil
    }
    func parar() async -> SessaoGravacao.Resultado {
        parouAguardando = true
        await withCheckedContinuation { continuacao = $0 }
        if let url = try? armazenamento.criarArquivoDeAudio(id: id, nome: Armazenamento.Nome.microfone) {
            try? SementesDeConversas.gravarVozSintetica(em: url, duracao: 1.5)
        }
        return SessaoGravacao.Resultado(
            id: id, pastaRelativa: Armazenamento.caminhoRelativo(id: id), duracao: 1.5,
            capturouAudioDoSistema: true, bytesMixagem: 0, avisos: []
        )
    }
}

private actor TransporteCloudKitSimulado: TransporteDeConversasCloudKit {
    func salvar(_ dados: Data, id: String, equipe: EquipeDisponivel) async throws {}
    func remover(id: String, equipe: EquipeDisponivel) async throws {}
    func alteracoes(da equipe: EquipeDisponivel, desde marcador: Data?) async throws -> AlteracoesDeConversasCloudKit {
        AlteracoesDeConversasCloudKit(registros: [], removidos: [], marcador: marcador, haMais: false)
    }
}
