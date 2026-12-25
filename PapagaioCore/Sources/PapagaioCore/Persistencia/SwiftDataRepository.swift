import Foundation
import os
import SwiftData

/// Repositório local da biblioteca. A configuração explícita `.none` mantém os dados somente neste
/// dispositivo. `@ModelActor` porque `ModelContext` não é `Sendable`: o ator garante que todo acesso ao
/// contexto acontece numa mesma fila.
@ModelActor
public actor SwiftDataRepository: ArquivoRepository {
    /// Falhas de persistência que não derrubam a operação, mas não podem ser
    /// silenciosas (ex.: palavras que não codificaram para JSON).
    private static let logger = Logger(subsystem: "PapagaioCore", category: "Persistencia")

    private enum ErroDeSalvamento: LocalizedError {
        case previewIncompleto

        var errorDescription: String? {
            "A conversa precisa ser carregada por completo antes de ser salva."
        }
    }

    /// O banco privado do iCloud espelha SwiftData entre aparelhos. O áudio fica no disco e sincroniza sob
    /// demanda por um caminho próprio. Sem conta, o espelho para; se o container falhar, como em builds sem
    /// entitlement, abra o banco local.
    public static func containerLocal(
        nome: String = "Papagaio",
        emMemoria: Bool = false,
        containerDoICloud: String? = nil
    ) throws -> ModelContainer {
        let schema = esquemaLocal()
        if let containerDoICloud, !emMemoria {
            let espelhada = ModelConfiguration(
                nome,
                schema: schema,
                cloudKitDatabase: .private(containerDoICloud)
            )
            do {
                return try ModelContainer(for: schema, configurations: [espelhada])
            } catch {
                logger.error(
                    "Banco sem espelho no iCloud: \(error.localizedDescription, privacy: .public)"
                )
            }
        }
        let configuracao = ModelConfiguration(
            nome,
            schema: schema,
            isStoredInMemoryOnly: emMemoria,
            cloudKitDatabase: .none
        )
        return try ModelContainer(for: schema, configurations: [configuracao])
    }

#if OMU_PERF
    public static func containerLocal(
        nome: String = "Papagaio",
        url: URL
    ) throws -> ModelContainer {
        let schema = esquemaLocal()
        let configuracao = ModelConfiguration(
            nome,
            schema: schema,
            url: url,
            cloudKitDatabase: .none
        )
        return try ModelContainer(for: schema, configurations: [configuracao])
    }
#endif

    private static func esquemaLocal() -> Schema {
        Schema([
            ArquivoPersistido.self,
            TrechoPersistido.self,
            InsightPersistido.self,
            NotaPersistida.self,
            EspacoPersistido.self,
        ])
    }

    // MARK: - ArquivoRepository

    /// A sincronização aplica o apagadoEm recebido para propagar restaurações. A gravação normal
    /// preserva a lixeira para que resultados tardios do pipeline não ressuscitem conversas.
    public func salvarRecebido(_ a: Arquivo) async throws {
        try await salvar(a)
        guard let persistido = try buscarPersistido(id: a.id),
              persistido.apagadoEm != a.apagadoEm
        else { return }
        persistido.apagadoEm = a.apagadoEm
        try modelContext.save()
    }

    public func salvar(_ a: Arquivo) async throws {
        // Um preview pode ter `palavras=[]` apenas porque a lista adiou o decode. Recusá-lo protege os
        // timestamps caso algum chamador esqueça de reidratar o arquivo antes de uma edição.
        guard a.possuiPalavrasComTimestamp != true else {
            throw ErroDeSalvamento.previewIncompleto
        }

        let existente = try buscarPersistido(id: a.id)
        let persistido = existente ?? ArquivoPersistido(id: a.id.rawValue)
        // Regrava apenas filhos alterados para reduzir exclusões e recriações no espelho iCloud e evitar
        // duplicar trechos em edições concorrentes.
        let atual = existente.map { Self.paraDominio($0) }

        persistido.titulo = a.titulo
        persistido.criadoEm = a.criadoEm
        persistido.importadoEm = a.importadoEm
        persistido.duracao = a.duracao
        persistido.pastaRelativa = a.pastaRelativa
        persistido.idExterno = a.idExterno
        persistido.usavaFones = a.usavaFones
        persistido.tituloManual = a.tituloManual
        persistido.engineTranscricao = a.engineTranscricao
        persistido.engineResumo = a.engineResumo
        // Uma atualização tardia do pipeline não pode ressuscitar um item que já foi movido para a
        // lixeira.
        if existente == nil || a.apagadoEm != nil {
            persistido.apagadoEm = a.apagadoEm
        }
        if persistido.espaco?.id != a.espaco.rawValue {
            persistido.espaco = try espacoPersistido(a.espaco)
        }

        if existente == nil { modelContext.insert(persistido) }

        // Trechos, insights e notas que mudaram são reescritos por inteiro. `ordem` preserva a sequência de
        // notas quando duas compartilham o mesmo timestamp.
        if atual?.trechos != a.trechos {
            regravarTrechos(a.trechos, em: persistido)
        }
        if atual?.resumo != a.resumo {
            regravarResumo(a.resumo, em: persistido)
        }

        if atual?.notas != a.notas {
            regravarNotas(a.notas, em: persistido)
        }

        try salvarContexto()
    }

    private func regravarNotas(_ notas: [NotaDaConversa], em persistido: ArquivoPersistido) {
        for antiga in persistido.notas ?? [] { modelContext.delete(antiga) }
        persistido.notas = []
        for (ordem, nota) in notas.enumerated() {
            let persistida = NotaPersistida(id: nota.id)
            persistida.texto = nota.texto
            persistida.start = nota.start
            persistida.critica = nota.critica
            persistida.tipo = nota.tipo.rawValue
            persistida.ordem = ordem
            persistida.arquivo = persistido
            modelContext.insert(persistida)
        }
    }

    /// Troca só o título, sem ler nem regravar a transcrição. O do resumo acompanha, porque é ele que o Mac
    /// mostra, e `tituloManual` impede que um resumo novo o troque. Título em branco não muda nada.
    public func renomear(_ id: ArquivoID, para titulo: String) async throws {
        let limpo = titulo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !limpo.isEmpty else { return }
        let persistido = try exigirPersistido(id: id)
        let doResumo = persistido.temResumo ? limpo.removendoPrefixoAta() : persistido.resumoTitulo
        guard persistido.titulo != limpo || persistido.tituloManual != true || persistido.resumoTitulo != doResumo
        else { return }
        persistido.titulo = limpo
        persistido.tituloManual = true
        persistido.resumoTitulo = doResumo
        try salvarContexto()
    }

    /// Cria ou troca as notas dadas e apaga as pedidas. As outras ficam como estão: a mesma conversa pode estar
    /// aberta em dois lugares, ou ter acabado de receber uma nota de outro aparelho. A transcrição não é tocada.
    /// - Returns: todas as notas da conversa, na ordem do áudio.
    @discardableResult
    public func mudarNotas(
        de id: ArquivoID, gravando: [NotaDaConversa] = [], apagando: Set<UUID> = []
    ) async throws -> [NotaDaConversa] {
        let persistido = try exigirPersistido(id: id)
        var registros: [NotaPersistida] = []
        for registro in persistido.notas ?? [] {
            if apagando.contains(registro.id) { modelContext.delete(registro) } else { registros.append(registro) }
        }
        for nota in gravando where !apagando.contains(nota.id) {
            if let registro = registros.first(where: { $0.id == nota.id }) {
                registro.atualizar(com: nota, ordem: registro.ordem)
            } else {
                let registro = NotaPersistida(id: nota.id)
                registro.arquivo = persistido
                modelContext.insert(registro)
                registro.atualizar(com: nota, ordem: .max)
                registros.append(registro)
            }
        }
        // No mesmo instante, a que entrou depois fica depois.
        registros.sort { ($0.start, $0.ordem) < ($1.start, $1.ordem) }
        for (ordem, registro) in registros.enumerated() where registro.ordem != ordem { registro.ordem = ordem }
        if modelContext.hasChanges { try salvarContexto() }
        return registros.map(\.noDominio)
    }

    /// O mesmo que `salvarResultadoDoProcessamento`, para quem só processa conversa que já está no banco: se ela
    /// foi apagada para sempre enquanto isso, não volta.
    /// - Returns: `false` se a conversa não existe mais.
    public func salvarResultadoSeExistir(_ a: Arquivo, partes: PartesDoProcessamento) async throws -> Bool {
        guard try buscarPersistido(id: a.id) != nil else { return false }
        try await salvarResultadoDoProcessamento(a, partes: partes)
        return true
    }

    /// Ver `ArquivoRepository.salvarResultadoDoProcessamento`. Registro que ainda não existe (CLI, que
    /// processa sem ter salvo antes) é gravado por inteiro. O que já existe só recebe as partes pedidas.
    public func salvarResultadoDoProcessamento(
        _ a: Arquivo,
        partes: PartesDoProcessamento
    ) async throws {
        guard let persistido = try buscarPersistido(id: a.id) else {
            try await salvar(a)
            return
        }

        if partes.contains(.transcricao) {
            guard a.possuiPalavrasComTimestamp != true else {
                throw ErroDeSalvamento.previewIncompleto
            }
            regravarTrechos(a.trechos, em: persistido)
            persistido.engineTranscricao = a.engineTranscricao
        }

        if partes.contains(.resumo) {
            var resumo = a.resumo
            // Título escolhido pela pessoa vence o que o modelo inventou —
            // a interface mostra o título do resumo quando ele existe.
            if persistido.tituloManual == true, let gerado = resumo {
                resumo = Resumo(
                    titulo: persistido.titulo,
                    visaoGeral: gerado.visaoGeral,
                    temas: gerado.temas,
                    citacoes: gerado.citacoes,
                    proximosPassos: gerado.proximosPassos
                )
            }
            regravarResumo(resumo, em: persistido)
            persistido.engineResumo = a.engineResumo
        }

        try salvarContexto()
    }

    /// Caminhos de mídia de todos os registros — qualquer espaço, ativos e na lixeira. Serve para
    /// reconhecer, na abertura, pastas de gravação que ficaram no disco sem registro (app encerrado no meio
    /// da gravação).
    public func pastasRelativasConhecidas() throws -> Set<String> {
        let todos = try modelContext.fetch(FetchDescriptor<ArquivoPersistido>())
        return Set(todos.map(\.pastaRelativa).filter { !$0.isEmpty })
    }

    private func regravarResumo(_ resumo: Resumo?, em persistido: ArquivoPersistido) {
        persistido.temResumo = resumo != nil
        persistido.resumoTitulo = resumo?.titulo ?? ""
        persistido.resumoVisaoGeral = resumo?.visaoGeral ?? ""
        for antigo in persistido.insights ?? [] { modelContext.delete(antigo) }
        persistido.insights = []
        if let resumo {
            inserirInsights(de: resumo, em: persistido)
        }
    }

    private func regravarTrechos(_ trechos: [Trecho], em persistido: ArquivoPersistido) {
        for antigo in persistido.trechos ?? [] { modelContext.delete(antigo) }
        persistido.trechos = []

        let encoder = JSONEncoder()
        for trecho in trechos {
            let t = TrechoPersistido(id: trecho.id)
            t.start = trecho.start
            t.fim = trecho.end
            t.texto = trecho.texto
            t.speaker = trecho.speaker
            // Sem palavras, persiste nil e a leitura usa o Text inteiro. Propague erros de codificação para
            // que a perda de timestamps por palavra seja diagnosticável.
            if trecho.palavras.isEmpty {
                t.palavrasJSON = nil
            } else {
                do {
                    t.palavrasJSON = try encoder.encode(trecho.palavras)
                } catch {
                    Self.logger.error(
                        "Palavras do trecho \(trecho.id.uuidString) não codificaram: \(error.localizedDescription, privacy: .public). O trecho segue sem timestamps."
                    )
                    t.palavrasJSON = nil
                }
            }
            t.arquivo = persistido
            modelContext.insert(t)
        }
    }

    /// Consulte título primeiro. localizedStandardContains ignora caixa e diacríticos; [Arquivo] permite
    /// trocar o backend por FTS5 sem expor pontuação.
    public func buscar(termo: String, espaco: EspacoID) async throws -> [Arquivo] {
        let limpo = termo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !limpo.isEmpty else { return [] }
        let alvo = espaco.rawValue

        let ordem = [SortDescriptor(\ArquivoPersistido.criadoEm, order: .reverse)]

        // Bucket A — o termo está no título.
        var porTitulo = FetchDescriptor<ArquivoPersistido>(
            predicate: #Predicate { $0.titulo.localizedStandardContains(limpo) },
            sortBy: ordem
        )
        porTitulo.relationshipKeyPathsForPrefetching = [\.trechos, \.insights, \.notas]
        let bucketA = try modelContext.fetch(porTitulo)
            .filter { $0.apagadoEm == nil && $0.espaco?.id == alvo }
            // O descritor usa `criadoEm` porque SwiftData não traduz a coalescência de `importadoEm ??
            // criadoEm` para SQL de forma portátil.
            .sorted { ($0.importadoEm ?? $0.criadoEm) > ($1.importadoEm ?? $1.criadoEm) }
        let idsDoTitulo = Set(bucketA.map(\.id))

        // Una quatro consultas de corpo. O compilador não consegue checar um #Predicate único com as
        // alternativas atravessando relações.
        var porCorpo: [ArquivoPersistido] = []
        var jaVistos = idsDoTitulo

        func acrescentar(_ encontrados: [ArquivoPersistido]) {
            for arquivo in encontrados where !jaVistos.contains(arquivo.id) {
                jaVistos.insert(arquivo.id)
                porCorpo.append(arquivo)
            }
        }

        var porVisaoGeral = FetchDescriptor<ArquivoPersistido>(
            predicate: #Predicate { $0.resumoVisaoGeral.localizedStandardContains(limpo) },
            sortBy: ordem
        )
        porVisaoGeral.relationshipKeyPathsForPrefetching = [\.trechos, \.insights, \.notas]
        acrescentar(try modelContext.fetch(porVisaoGeral).filter {
            $0.apagadoEm == nil && $0.espaco?.id == alvo
        })

        let porTrecho = FetchDescriptor<TrechoPersistido>(
            predicate: #Predicate { $0.texto.localizedStandardContains(limpo) }
        )
        acrescentar(
            try modelContext.fetch(porTrecho)
                .compactMap(\.arquivo)
                .filter { $0.apagadoEm == nil && $0.espaco?.id == alvo }
        )

        let porInsight = FetchDescriptor<InsightPersistido>(
            predicate: #Predicate { $0.texto.localizedStandardContains(limpo) }
        )
        acrescentar(
            try modelContext.fetch(porInsight)
                .compactMap(\.arquivo)
                .filter { $0.apagadoEm == nil && $0.espaco?.id == alvo }
        )

        let porNota = FetchDescriptor<NotaPersistida>(
            predicate: #Predicate { $0.texto.localizedStandardContains(limpo) }
        )
        acrescentar(
            try modelContext.fetch(porNota)
                .compactMap(\.arquivo)
                .filter { $0.apagadoEm == nil && $0.espaco?.id == alvo }
        )

        // Ordena a busca pela entrada na biblioteca. Em importações, criadoEm é a data original da
        // gravação.
        porCorpo.sort { ($0.importadoEm ?? $0.criadoEm) > ($1.importadoEm ?? $1.criadoEm) }
        return (bucketA + porCorpo).map { Self.paraDominio($0) }
    }

    public func listar(espaco: EspacoID) async throws -> [Arquivo] {
        let alvo = espaco.rawValue
        var descritor = FetchDescriptor<ArquivoPersistido>(
            predicate: #Predicate { $0.espaco?.id == alvo && $0.apagadoEm == nil },
            sortBy: [SortDescriptor(\.criadoEm, order: .reverse)]
        )
        descritor.relationshipKeyPathsForPrefetching = [\.trechos, \.insights, \.notas]
        return try modelContext.fetch(descritor).map { Self.paraDominio($0) }
    }

    /// Preview dos cartões: conserva texto e timeline para a busca local, mas
    /// adia o decode de `palavrasJSON` até a conversa ser aberta.
    public func listarParaBiblioteca(espaco: EspacoID) async throws -> [Arquivo] {
        let alvo = espaco.rawValue
        var descritor = FetchDescriptor<ArquivoPersistido>(
            predicate: #Predicate { $0.espaco?.id == alvo && $0.apagadoEm == nil },
            sortBy: [SortDescriptor(\.criadoEm, order: .reverse)]
        )
        descritor.relationshipKeyPathsForPrefetching = [\.trechos, \.insights, \.notas]
        return try modelContext.fetch(descritor).map {
            Self.paraDominio($0, decodificarPalavras: false)
        }
    }

    /// Itens removidos da biblioteca continuam persistidos e com o áudio no
    /// disco até que a pessoa confirme a exclusão definitiva na lixeira.
    public func listarNaLixeira(espaco: EspacoID) async throws -> [Arquivo] {
        let alvo = espaco.rawValue
        var descritor = FetchDescriptor<ArquivoPersistido>(
            predicate: #Predicate { $0.espaco?.id == alvo && $0.apagadoEm != nil }
        )
        descritor.relationshipKeyPathsForPrefetching = [\.trechos, \.insights, \.notas]

        return try modelContext.fetch(descritor)
            .sorted { ($0.apagadoEm ?? .distantPast) > ($1.apagadoEm ?? .distantPast) }
            .map { Self.paraDominio($0) }
    }

    /// Cartões da lixeira sem materializar arrays de palavras.
    public func listarNaLixeiraParaBiblioteca(espaco: EspacoID) async throws -> [Arquivo] {
        let alvo = espaco.rawValue
        var descritor = FetchDescriptor<ArquivoPersistido>(
            predicate: #Predicate { $0.espaco?.id == alvo && $0.apagadoEm != nil }
        )
        descritor.relationshipKeyPathsForPrefetching = [\.trechos, \.insights, \.notas]
        return try modelContext.fetch(descritor)
            .sorted { ($0.apagadoEm ?? .distantPast) > ($1.apagadoEm ?? .distantPast) }
            .map { Self.paraDominio($0, decodificarPalavras: false) }
    }

    /// Busca todos os timestamps de palavra apenas quando o detalhe os exige.
    public func buscarCompleto(id: ArquivoID) async throws -> Arquivo? {
        let alvo = id.rawValue
        var descritor = FetchDescriptor<ArquivoPersistido>(
            predicate: #Predicate { $0.id == alvo }
        )
        descritor.relationshipKeyPathsForPrefetching = [\.trechos, \.insights, \.notas]
        guard let persistido = try modelContext.fetch(descritor).first else { return nil }
        return Self.paraDominio(persistido)
    }

    /// Move o registro para a lixeira sem alterar `pastaRelativa`. Mover a pasta de mídia aqui tornaria a
    /// restauração mais frágil e não traz ganho: ela já está isolada no container do app.
    public func moverParaLixeira(_ id: ArquivoID) async throws {
        guard let persistido = try buscarPersistido(id: id) else { return }
        guard persistido.apagadoEm == nil else { return }
        persistido.apagadoEm = Date()
        try salvarContexto()
    }

    /// Devolve o mesmo registro — incluindo trechos, resumo e pasta de áudio — à listagem normal.
    public func restaurar(_ id: ArquivoID) async throws {
        guard let persistido = try buscarPersistido(id: id) else { return }
        guard persistido.apagadoEm != nil else { return }
        persistido.apagadoEm = nil
        try salvarContexto()
    }

    /// Apaga o registro e os arquivos em disco de maneira definitiva. Critério de aceite da lixeira: apenas
    /// esta ação apaga também a pasta de mídia. Deixar o áudio órfão no container é vazamento de
    /// disco que a pessoa não tem como limpar.
    public func apagar(_ id: ArquivoID) async throws {
        try await apagar(id) { relativo in
            try Armazenamento.padrao().removerGravacao(relativa: relativo)
        }
    }

    /// Mesmo fluxo, removendo a mídia do armazenamento de quem chama. A variante sem argumento usa sempre o
    /// container padrão: uma biblioteca aberta sobre outra raiz apagava o registro e deixava o áudio no
    /// disco.
    public func apagar(_ id: ArquivoID, em armazenamento: Armazenamento) async throws {
        try await apagar(id) { relativo in
            try armazenamento.removerGravacao(relativa: relativo)
        }
    }

    /// Mesmo fluxo com a remoção da mídia injetável — os testes simulam a falha dela sem tocar o disco
    /// real do usuário.
    func apagar(_ id: ArquivoID, removerMidia: (String) throws -> Void) async throws {
        guard let persistido = try buscarPersistido(id: id) else { return }
        guard persistido.apagadoEm != nil else {
            throw ErroLixeira.arquivoNaoEstaNaLixeira
        }

        let relativo = persistido.pastaRelativa

        // Apague a mídia antes do registro para preservar o caminho se a remoção falhar. Se save falhar, a
        // próxima tentativa aceita a pasta já ausente e remove o registro.
        if !relativo.isEmpty {
            do {
                try removerMidia(relativo)
            } catch ErroArmazenamento.caminhoDeGravacaoInvalido {
                // Um caminho fora do formato `Gravacoes/<nome>` nunca é apagado do disco — mas também
                // não pode prender o registro na lixeira para sempre. Sai o registro; o caso fica no log.
                Self.logger.error(
                    "Registro apagado sem remover mídia: caminho fora do padrão (\(relativo, privacy: .private))"
                )
            }
        }

        modelContext.delete(persistido)
        try salvarContexto()
    }

    /// Exclui todos os registros de um espaço, ativos e na lixeira. É usado somente pela remoção da
    /// conta; por isso não aplica a regra de que o arquivo precisa passar antes pela lixeira.
    public func apagarTodosOsDados(espaco: EspacoID) throws {
        let alvo = espaco.rawValue
        let descritor = FetchDescriptor<ArquivoPersistido>(
            predicate: #Predicate { $0.espaco?.id == alvo }
        )
        for arquivo in try modelContext.fetch(descritor) {
            modelContext.delete(arquivo)
        }

        let descritorDoEspaco = FetchDescriptor<EspacoPersistido>(
            predicate: #Predicate { $0.id == alvo }
        )
        for espacoPersistido in try modelContext.fetch(descritorDoEspaco) {
            modelContext.delete(espacoPersistido)
        }
        try salvarContexto()
    }

    /// Remove somente um registro que acabou de ser salvo por uma operação invalidada. É a compensação
    /// de uma corrida entre save e exclusão de perfil; a mídia correspondente é tratada pelo chamador.
    public func descartarRegistro(_ id: ArquivoID) throws {
        guard let persistido = try buscarPersistido(id: id) else { return }
        modelContext.delete(persistido)
        try salvarContexto()
    }

    /// A migração idempotente reúne conversas ativas, excluídas e sem espaço no pessoal antes de listar.
    /// Ao reconciliar espaços entre aparelhos iCloud, mova todos os registros e deixe a origem vazia para
    /// evitar exclusão em cascata.
    @discardableResult
    public func moverArquivos(doEspaco origem: EspacoID, para destino: EspacoID) throws -> Int {
        guard origem != destino else { return 0 }
        let alvo = origem.rawValue
        let descritor = FetchDescriptor<ArquivoPersistido>(
            predicate: #Predicate { $0.espaco?.id == alvo }
        )
        let arquivos = try modelContext.fetch(descritor)
        guard !arquivos.isEmpty else { return 0 }
        let espacoDestino = try espacoPersistido(destino)
        for arquivo in arquivos {
            arquivo.espaco = espacoDestino
        }
        try salvarContexto()
        return arquivos.count
    }

    // MARK: - Apoio

    /// Sem rollback, uma falha de disco deixa os objetos em memória marcados para inserção, edição ou
    /// exclusão e uma operação posterior pode persistir esse estado parcial por acidente.
    private func salvarContexto() throws {
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            throw error
        }
    }

    private func buscarPersistido(id: ArquivoID) throws -> ArquivoPersistido? {
        let alvo = id.rawValue
        let descritor = FetchDescriptor<ArquivoPersistido>(
            predicate: #Predicate { $0.id == alvo }
        )
        return try modelContext.fetch(descritor).first
    }

    /// Numa edição, conversa ausente é erro: sem ele, o que a pessoa escreveu sumiria calado.
    private func exigirPersistido(id: ArquivoID) throws -> ArquivoPersistido {
        guard let persistido = try buscarPersistido(id: id) else {
            throw ErroDaBiblioteca.conversaInexistente
        }
        return persistido
    }

    private func espacoPersistido(_ id: EspacoID) throws -> EspacoPersistido {
        let alvo = id.rawValue
        let descritor = FetchDescriptor<EspacoPersistido>(
            predicate: #Predicate { $0.id == alvo }
        )
        if let existente = try modelContext.fetch(descritor).first { return existente }

        let novo = EspacoPersistido(id: alvo, nome: "Meu espaço")
        modelContext.insert(novo)
        return novo
    }

    private func inserirInsights(de resumo: Resumo, em arquivo: ArquivoPersistido) {
        var ordem = 0
        func inserir(_ tipo: String, texto: String, detalhe: String? = nil,
                     start: TimeInterval? = nil, speaker: String? = nil) {
            let insight = InsightPersistido()
            insight.tipo = tipo
            insight.texto = texto
            insight.detalhe = detalhe
            insight.start = start
            insight.speaker = speaker
            insight.ordem = ordem
            insight.arquivo = arquivo
            modelContext.insert(insight)
            ordem += 1
        }

        for tema in resumo.temas {
            inserir(TipoDeInsight.tema, texto: tema.titulo, detalhe: tema.detalhe)
        }
        for citacao in resumo.citacoes {
            inserir(TipoDeInsight.citacao, texto: citacao.texto,
                    start: citacao.start, speaker: citacao.speaker)
        }
        for passo in resumo.proximosPassos {
            inserir(TipoDeInsight.proximoPasso, texto: passo.descricao,
                    detalhe: passo.responsavel)
        }
    }

    // MARK: - Mapeamento para o domínio

    /// Palavra que vira só o código (caso do `[_BEG_]` isolado) fica vazia e é descartada pelo `filter` do
    /// chamador.
    static func curarTextoDePalavraLegada(_ texto: String) -> String {
        texto.replacingOccurrences(of: #"\[_[^]]*\]"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    static func paraDominio(
        _ p: ArquivoPersistido,
        decodificarPalavras: Bool = true
    ) -> Arquivo {
        let trechosPersistidos = (p.trechos ?? []).sorted { $0.start < $1.start }
        let possuiPalavrasComTimestamp = trechosPersistidos.contains {
            Self.possuiPalavrasCodificadas($0.palavrasJSON)
        }
        let trechos = trechosPersistidos.map { pTrecho in
            let palavras: [Palavra]
            if decodificarPalavras {
                palavras = Self.decodificarPalavras(pTrecho.palavrasJSON, trecho: pTrecho.id)?
                    .map {
                        Palavra(
                            id: $0.id,
                            start: $0.start,
                            end: $0.end,
                            texto: curarTextoDePalavraLegada($0.texto),
                            confianca: $0.confianca,
                            noSpeechProb: $0.noSpeechProb,
                            // A diarização sobrevive ao round-trip: sem isto os falantes somiam ao reabrir
                            // o app (o init com default apagava o campo).
                            falanteAcustico: $0.falanteAcustico
                        )
                    }
                    .filter { !$0.texto.isEmpty } ?? []
            } else {
                palavras = []
            }

            return Trecho(
                id: pTrecho.id,
                start: pTrecho.start,
                end: pTrecho.fim,
                texto: pTrecho.texto,
                speaker: pTrecho.speaker,
                palavras: palavras,
                // Derivada das palavras, que são persistidas com a confiança
                // de cada uma: o selo por trecho volta sem campo novo no banco.
                confianca: Trecho.confiancaMedia(palavras)
            )
        }

        let insights = (p.insights ?? []).sorted { $0.ordem < $1.ordem }
        let notas = (p.notas ?? [])
            .sorted {
                $0.start == $1.start
                    ? $0.ordem < $1.ordem
                    : $0.start < $1.start
            }
            .map(\.noDominio)
        var resumo: Resumo?
        if p.temResumo {
            resumo = Resumo(
                titulo: p.resumoTitulo,
                visaoGeral: p.resumoVisaoGeral,
                temas: insights.filter { $0.tipo == TipoDeInsight.tema }
                    .map { Tema(titulo: $0.texto, detalhe: $0.detalhe ?? "") },
                citacoes: insights.filter { $0.tipo == TipoDeInsight.citacao }
                    .map { Citacao(texto: $0.texto, speaker: $0.speaker, start: $0.start) },
                proximosPassos: insights.filter { $0.tipo == TipoDeInsight.proximoPasso }
                    .map { ProximoPasso(descricao: $0.texto, responsavel: $0.detalhe) }
            )
        }

        return Arquivo(
            id: ArquivoID(rawValue: p.id),
            titulo: p.titulo,
            criadoEm: p.criadoEm,
            duracao: p.duracao,
            pastaRelativa: p.pastaRelativa,
            espaco: p.espaco.map { EspacoID(rawValue: $0.id) } ?? .legado,
            trechos: trechos,
            notas: notas,
            resumo: resumo,
            engineTranscricao: p.engineTranscricao,
            engineResumo: p.engineResumo,
            apagadoEm: p.apagadoEm,
            idExterno: p.idExterno,
            importadoEm: p.importadoEm,
            usavaFones: p.usavaFones,
            possuiPalavrasComTimestamp: decodificarPalavras ? nil : possuiPalavrasComTimestamp,
            tituloManual: p.tituloManual
        )
    }

    /// A ausência de palavras é esperada. Registre JSON inválido para diagnosticar a perda de navegação
    /// por palavra.
    private static func decodificarPalavras(_ json: Data?, trecho: UUID) -> [Palavra]? {
        guard let json, !json.isEmpty else { return nil }
        do {
            return try JSONDecoder().decode([Palavra].self, from: json)
        } catch {
            logger.error(
                "Palavras do trecho \(trecho.uuidString) não decodificaram: \(error.localizedDescription, privacy: .public). O trecho segue sem timestamps."
            )
            return nil
        }
    }

    /// Reconhece `[]` sem instanciar `Palavra`; o encoder do app serializa
    /// arrays sem espaços, e os espaços em branco são aceitos para legado.
    private static func possuiPalavrasCodificadas(_ json: Data?) -> Bool {
        guard let json else { return false }
        var indice = json.startIndex
        while indice < json.endIndex, [9, 10, 13, 32].contains(json[indice]) {
            indice = json.index(after: indice)
        }
        guard indice < json.endIndex, json[indice] == 91 else { return false }
        indice = json.index(after: indice)
        while indice < json.endIndex, [9, 10, 13, 32].contains(json[indice]) {
            indice = json.index(after: indice)
        }
        return indice < json.endIndex && json[indice] != 93
    }
}

private extension NotaPersistida {
    var noDominio: NotaDaConversa {
        NotaDaConversa(
            id: id, texto: texto, start: start, critica: critica, tipo: TipoDeNotaDaConversa(rawValue: tipo) ?? .nota
        )
    }

    /// Escreve só o campo diferente: atribuir o mesmo valor já conta como mudança para o iCloud.
    func atualizar(com nota: NotaDaConversa, ordem novaOrdem: Int) {
        if texto != nota.texto { texto = nota.texto }
        if start != nota.start { start = nota.start }
        if critica != nota.critica { critica = nota.critica }
        if tipo != nota.tipo.rawValue { tipo = nota.tipo.rawValue }
        if ordem != novaOrdem { ordem = novaOrdem }
    }
}

public enum ErroDaBiblioteca: LocalizedError, Equatable {
    /// Apagada aqui ou em outro aparelho antes de a edição chegar ao banco.
    case conversaInexistente

    public var errorDescription: String? {
        switch self {
        case .conversaInexistente:
            "Esta conversa não está mais na biblioteca."
        }
    }
}

/// Ações irreversíveis só podem partir da coleção Lixeira. A interface já aplica essa regra, mas o
/// repositório a repete para proteger chamadas futuras e estados visuais desatualizados.
public enum ErroLixeira: LocalizedError, Equatable {
    case arquivoNaoEstaNaLixeira

    public var errorDescription: String? {
        switch self {
        case .arquivoNaoEstaNaLixeira:
            "Mova o arquivo para a lixeira antes de apagá-lo definitivamente."
        }
    }
}
