import Foundation
import Observation
import os
import PapagaioCore

/// Conversas do espaço pessoal: lista, busca, lixeira e o que muda nelas.
///
/// A lista guarda só cartões leves. A transcrição inteira é lida quando a
/// conversa abre e solta quando ela fecha.
@MainActor
@Observable
final class BibliotecaIOS {
    private static let logger = Logger(subsystem: "com.papagaio.Papagaio", category: "biblioteca")
    /// Mesmo prazo do Mac (`PrazoDaLixeira`).
    static let diasNaLixeira = 30

    private(set) var cartoes: [CartaoDaConversa] = []
    private(set) var lixeira: [CartaoDaConversa] = []
    /// `true` depois da primeira leitura: antes disso, lista vazia não quer
    /// dizer biblioteca vazia.
    private(set) var carregada = false
    private(set) var importando = false
    /// Sobe quando a conversa mudou no banco por fora da tela aberta
    /// (transcrição pronta, resumo, outro aparelho).
    private(set) var revisoes: [ArquivoID: Int] = [:]
    /// Sobe a cada nota gravada: o texto dela não aparece no cartão, mas a
    /// busca precisa procurar de novo.
    private(set) var mudancasNasNotas = 0

    @ObservationIgnored let armazenamento: Armazenamento
    @ObservationIgnored private let icloud: ICloudPessoalIOS
    @ObservationIgnored private let pastas: PastasIOS
    @ObservationIgnored private let avisos: Avisos
    @ObservationIgnored private var repositorio: SwiftDataRepository?

    /// Conversa nova com áudio neste aparelho: hora de transcrever.
    @ObservationIgnored var aoChegarConversa: @MainActor (ArquivoID) -> Void = { _ in }
    @ObservationIgnored var aoApagar: @MainActor (ArquivoID) -> Void = { _ in }
    @ObservationIgnored var aoRenomear: @MainActor (ArquivoID) -> Void = { _ in }
    @ObservationIgnored var aoRestaurar: @MainActor (ArquivoID) -> Void = { _ in }
    /// A gravação aberta ou que ainda está sendo guardada: a recuperação não
    /// mexe nela.
    @ObservationIgnored var gravadorCuidaDe: @MainActor (UUID) -> Bool = { _ in false }
    @ObservationIgnored private var recuperando = false
    /// Quando cada conversa saiu da lista por aqui. Uma leitura começada antes
    /// ainda a vê, e não pode trazê-la de volta.
    @ObservationIgnored private var saidas: [ArquivoID: ContinuousClock.Instant] = [:]
    /// O contrário: quando cada uma entrou por aqui. Uma leitura começada antes
    /// não a conhece, e não pode tirá-la.
    @ObservationIgnored private var entradas: [ArquivoID: ContinuousClock.Instant] = [:]
    /// Saindo do banco agora: o pedido de remoção no iCloud ainda não vale.
    @ObservationIgnored private var apagandoDeVez: Set<ArquivoID> = []

    init(armazenamento: Armazenamento, icloud: ICloudPessoalIOS, pastas: PastasIOS, avisos: Avisos) {
        self.armazenamento = armazenamento
        self.icloud = icloud
        self.pastas = pastas
        self.avisos = avisos
    }

    func conectar(_ repositorio: SwiftDataRepository) {
        self.repositorio = repositorio
    }

    func cartao(_ id: ArquivoID) -> CartaoDaConversa? {
        cartoes.first { $0.id == id }
    }

    // MARK: - Leitura

    func carregar() async {
        guard let repositorio else { return }
        let inicio = ContinuousClock.now
        do {
            let lidos = try await repositorio.listarCartoes(espaco: icloud.espaco)
                .filter { aindaVale($0.id, lidoEm: inicio) }
            let conhecidos = Set(lidos.map(\.id))
            let recentes = cartoes.filter { cartao in
                !conhecidos.contains(cartao.id) && entradas[cartao.id].map { $0 >= inicio } == true
            }
            let novos = recentes.isEmpty
                ? lidos : (recentes + lidos).sorted { $0.entradaNaBiblioteca > $1.entradaNaBiblioteca }
            if novos != cartoes { cartoes = novos }
            icloud.enviarPendentes(novos)
        } catch {
            Self.logger.error("lista não carregada: \(error.localizedDescription, privacy: .public)")
            avisos.erro("Não foi possível ler as conversas. Puxe a lista para baixo para tentar de novo.")
        }
        carregada = true
    }

    /// Relê a lista e avisa as telas abertas que algo pode ter mudado.
    func recarregarPorMudancaDeFora() async {
        await carregar()
        for id in revisoes.keys { revisoes[id, default: 0] += 1 }
    }

    /// A conversa inteira, com transcrição e palavras.
    func abrir(_ id: ArquivoID) async throws -> Arquivo? {
        revisoes[id] = revisoes[id] ?? 0
        return try await repositorio?.buscarCompleto(id: id)
    }

    func buscar(_ termo: String) async throws -> [AchadoDaBusca] {
        guard let repositorio else { return [] }
        return try await repositorio.buscarCartoes(termo: termo, espaco: icloud.espaco)
    }

    /// O pipeline terminou com ela. Lê o banco em vez de confiar no que ele
    /// devolve: enquanto trabalhava, a conversa pode ter sido renomeada,
    /// anotada ou apagada.
    func atualizar(_ id: ArquivoID) async {
        guard let repositorio else { return }
        let inicio = ContinuousClock.now
        do {
            if let cartao = try await repositorio.cartao(id: id), cartao.apagadoEm == nil {
                if aindaVale(id, lidoEm: inicio) { substituir(cartao) }
            } else {
                cartoes.removeAll { $0.id == id }
            }
        } catch {
            Self.logger.error("cartão não relido: \(error.localizedDescription, privacy: .public)")
        }
        revisoes[id, default: 0] += 1
    }

    private func aindaVale(_ id: ArquivoID, lidoEm inicio: ContinuousClock.Instant) -> Bool {
        saidas[id].map { $0 < inicio } ?? true
    }

    private func substituir(_ cartao: CartaoDaConversa) {
        if let indice = cartoes.firstIndex(where: { $0.id == cartao.id }) {
            cartoes[indice] = cartao
        } else if cartao.apagadoEm == nil {
            let indice = cartoes.firstIndex { $0.entradaNaBiblioteca < cartao.entradaNaBiblioteca } ?? cartoes.count
            cartoes.insert(cartao, at: indice)
        }
    }

    // MARK: - Mudanças

    @discardableResult
    func renomear(_ id: ArquivoID, para titulo: String) async -> Bool {
        let limpo = titulo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let repositorio, !limpo.isEmpty else { return false }
        do {
            try await repositorio.renomear(id, para: limpo)
            await atualizar(id)
            aoRenomear(id)
            return true
        } catch {
            avisos.erro("O nome não foi salvo. Tente de novo.")
            return false
        }
    }

    /// Só mexe nas notas pedidas. Devolve todas as da conversa, ou `nil` se
    /// não deu para gravar.
    func mudarNotas(
        de id: ArquivoID, gravando: [NotaDaConversa] = [], apagando: Set<UUID> = []
    ) async -> [NotaDaConversa]? {
        guard let repositorio else { return nil }
        do {
            let notas = try await repositorio.mudarNotas(de: id, gravando: gravando, apagando: apagando)
            if let indice = cartoes.firstIndex(where: { $0.id == id }) {
                cartoes[indice].quantidadeDeNotas = notas.count
            }
            mudancasNasNotas += 1
            return notas
        } catch {
            avisos.erro("A nota não foi salva. Copie o texto e tente de novo.")
            return nil
        }
    }

    /// Guarda uma gravação que acabou de ser concluída.
    func guardar(_ gravacao: GravacaoConcluida) async -> ArquivoID? {
        let arquivo = arquivo(de: gravacao)
        guard await acrescentar(arquivo) else {
            avisos.erro("O áudio está salvo, mas a conversa não entrou na lista. Ela volta quando você reabrir o app.")
            return nil
        }
        return arquivo.id
    }

    /// Guarda uma gravação recebida do Apple Watch e avisa na interface.
    func guardarDoRelogio(_ arquivo: Arquivo) async -> Bool {
        guard await acrescentar(arquivo) else { return false }
        avisos.mostrar("Gravação do relógio recebida", simbolo: "applewatch", tom: .sucesso)
        return true
    }

    /// A gravação descartada nasce na lixeira, num passo só: em nenhum momento
    /// aparece na lista, é transcrita ou sobe para o iCloud.
    func guardarNaLixeira(_ gravacao: GravacaoConcluida) async -> Bool {
        guard let repositorio else { return false }
        var arquivo = arquivo(de: gravacao)
        arquivo.apagadoEm = .now
        do {
            try await repositorio.salvar(arquivo)
        } catch {
            Self.logger.error("descartada não salva: \(error.localizedDescription, privacy: .public)")
            avisos.erro("Não foi possível descartar. A gravação volta quando você reabrir o app.")
            return false
        }
        entrarNaLixeira(CartaoDaConversa(arquivo), aviso: "Gravação descartada")
        return true
    }

    private func arquivo(de gravacao: GravacaoConcluida) -> Arquivo {
        Arquivo(
            id: ArquivoID(rawValue: gravacao.id),
            titulo: Self.tituloProvisorio(em: gravacao.criadaEm),
            criadoEm: gravacao.criadaEm,
            duracao: gravacao.duracao,
            pastaRelativa: gravacao.pastaRelativa,
            espaco: icloud.espaco,
            notas: gravacao.notas,
            usavaFones: gravacao.usavaFones
        )
    }

    private func acrescentar(_ arquivo: Arquivo) async -> Bool {
        guard let repositorio else { return false }
        do {
            try await repositorio.salvar(arquivo)
        } catch {
            Self.logger.error("conversa não salva: \(error.localizedDescription, privacy: .public)")
            return false
        }
        entradas[arquivo.id] = .now
        substituir(CartaoDaConversa(arquivo))
        icloud.enviarPendentes([CartaoDaConversa(arquivo)])
        aoChegarConversa(arquivo.id)
        return true
    }

    /// "Conversa de terça, 14:20": diz quando foi sem repetir a data que já
    /// aparece embaixo.
    static func tituloProvisorio(em data: Date) -> String {
        let dia = data.formatted(.dateTime.weekday(.wide).locale(Locale(identifier: "pt_BR")))
        let hora = data.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(Locale(identifier: "pt_BR")))
        return "Conversa de \(dia), \(hora)"
    }

    // MARK: - Lixeira

    /// Vai para a lixeira e oferece desfazer: apagar por engano não pode
    /// custar uma reunião inteira.
    func apagar(_ id: ArquivoID) async {
        guard let repositorio, let cartao = cartao(id) else { return }
        cartoes.removeAll { $0.id == id }
        // Até o banco confirmar, nenhuma leitura pode trazê-la de volta.
        saidas[id] = .now + .seconds(86_400)
        do {
            try await repositorio.moverParaLixeira(id)
        } catch {
            saidas[id] = nil
            substituir(cartao)
            avisos.erro("Não foi possível apagar. Tente de novo.")
            return
        }
        saidas[id] = .now
        aoApagar(id)
        var apagado = cartao
        apagado.apagadoEm = .now
        // O nome importa: quem deslizou a linha errada só percebe por ele.
        entrarNaLixeira(apagado, aviso: "“\(cartao.titulo)” apagada")
    }

    private func entrarNaLixeira(_ cartao: CartaoDaConversa, aviso: String) {
        lixeira.insert(cartao, at: 0)
        avisos.mostrar(aviso, simbolo: "trash.fill", acao: .init(titulo: "Desfazer") { [weak self] in
            Task { await self?.restaurar(cartao.id) }
        })
    }

    func restaurar(_ id: ArquivoID) async {
        guard let repositorio else { return }
        do {
            try await repositorio.restaurar(id)
            saidas[id] = nil
            entradas[id] = .now
            lixeira.removeAll { $0.id == id }
            if let cartao = try await repositorio.cartao(id: id) {
                substituir(cartao)
                if !cartao.foiTranscrita, temAudioLocal(cartao) { aoChegarConversa(id) }
            }
            aoRestaurar(id)
        } catch {
            avisos.erro("Não foi possível restaurar. Tente de novo.")
        }
    }

    func carregarLixeira() async {
        guard let repositorio else { return }
        lixeira = (try? await repositorio.listarCartoesNaLixeira(espaco: icloud.espaco)) ?? lixeira
    }

    /// Sem volta: apaga o áudio, a transcrição e a cópia no iCloud.
    @discardableResult
    func apagarDeVez(_ id: ArquivoID) async -> Bool {
        guard let repositorio else { return false }
        // O expurgo e a pessoa podem pedir a mesma: quem chegou primeiro cuida.
        guard apagandoDeVez.insert(id).inserted else { return true }
        defer { apagandoDeVez.remove(id) }
        icloud.pedirRemocao(de: id)
        do {
            try await repositorio.apagar(id, em: armazenamento)
            lixeira.removeAll { $0.id == id }
            pastas.esquecer(id)
            icloud.removerAudios([id])
            return true
        } catch {
            icloud.desistirDaRemocao(de: id)
            avisos.erro("Não foi possível apagar para sempre. Tente de novo.")
            return false
        }
    }

    /// O pedido é anotado antes de a conversa sair do banco. Se o app fechou no
    /// meio, ela ainda está na lixeira e pode voltar: aí o áudio fica.
    func removerAudiosDoICloud() async {
        guard let repositorio else { return }
        var livres: [ArquivoID] = []
        for id in icloud.remocoesPedidas where !apagandoDeVez.contains(id) {
            guard let existe = try? await repositorio.cartao(id: id) != nil, !apagandoDeVez.contains(id) else { continue }
            if existe { icloud.desistirDaRemocao(de: id) } else { livres.append(id) }
        }
        icloud.removerAudios(livres)
    }

    func esvaziarLixeira() async {
        for cartao in lixeira where await !apagarDeVez(cartao.id) { return }
    }

    func expurgarVencidas(agora: Date = .now) async {
        await carregarLixeira()
        let vencidas = lixeira.filter { diasRestantes($0, agora: agora) <= 0 }
        for cartao in vencidas { await apagarDeVez(cartao.id) }
    }

    func diasRestantes(_ cartao: CartaoDaConversa, agora: Date = .now) -> Int {
        guard let apagadoEm = cartao.apagadoEm,
              let limite = Calendar.current.date(byAdding: .day, value: Self.diasNaLixeira, to: apagadoEm)
        else { return Self.diasNaLixeira }
        return max(0, Int((limite.timeIntervalSince(agora) / 86_400).rounded(.up)))
    }

    // MARK: - Importação

    /// `titulo` só para o que vem do próprio app: um arquivo da pessoa traz o
    /// nome dele.
    func importar(_ urls: [URL], titulo: String? = nil) async {
        guard repositorio != nil, !urls.isEmpty else { return }
        importando = true
        defer { importando = false }
        let importador = ImportadorAudio(armazenamento: armazenamento)
        var importadas = 0
        var falharam: [String] = []
        for url in urls {
            do {
                let resultado = try await importador.importar(de: url)
                let arquivo = Arquivo(
                    id: ArquivoID(rawValue: resultado.id),
                    titulo: titulo
                        ?? (resultado.tituloSugerido.isEmpty ? "Áudio importado" : resultado.tituloSugerido),
                    criadoEm: resultado.dataOriginal,
                    duracao: resultado.duracao,
                    pastaRelativa: resultado.pastaRelativa,
                    espaco: icloud.espaco,
                    importadoEm: .now
                )
                if await acrescentar(arquivo) { importadas += 1 } else { falharam.append(url.lastPathComponent) }
                descartarCopiaRecebida(url)
            } catch {
                Self.logger.error("importação falhou: \(error.localizedDescription, privacy: .public)")
                falharam.append(url.lastPathComponent)
            }
        }
        if let primeiro = falharam.first {
            avisos.erro(
                falharam.count == 1
                    ? "Não foi possível importar “\(primeiro)”. Confira se é um arquivo de áudio."
                    : "\(falharam.count) arquivos não foram importados. Confira se são de áudio."
            )
        } else if importadas > 0 {
            avisos.mostrar(
                importadas == 1 ? "Áudio importado" : "\(importadas) áudios importados",
                simbolo: "square.and.arrow.down.fill", tom: .sucesso
            )
        }
    }

    /// Áudio que chegou de outro app fica em `Documents/Inbox`; depois de
    /// importado, a cópia só ocuparia espaço.
    private func descartarCopiaRecebida(_ url: URL) {
        guard url.deletingLastPathComponent().lastPathComponent == "Inbox",
              let documentos = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first,
              url.standardizedFileURL.path.hasPrefix(documentos.standardizedFileURL.path)
        else { return }
        try? FileManager.default.removeItem(at: url)
    }

    func importarExemplo() async {
        guard let url = Bundle.main.url(forResource: "fala_ola_mundo", withExtension: "wav") else { return }
        await importar([url], titulo: "Conversa de exemplo")
    }

    // MARK: - Áudio em disco

    func temAudioLocal(_ cartao: CartaoDaConversa) -> Bool {
        !fontesDeAudio(cartao.semTranscricao(espaco: icloud.espaco)).isEmpty
    }

    /// Um ou dois canais, na ordem em que o player os toca.
    func fontesDeAudio(_ arquivo: Arquivo) -> [URL] {
        SincronizadorDeAudioNoICloud.fontes(de: arquivo, em: armazenamento)
    }

    // MARK: - Gravação que não chegou a ser concluída

    /// O banco só conhece a conversa quando ela é concluída. Se o app caiu no
    /// meio, o áudio ficou no disco e o rascunho diz qual é: aqui ela volta
    /// para a lista, com as notas que já tinham sido escritas.
    ///
    /// Só o rascunho conta. Pasta sem registro pode ser uma conversa apagada
    /// em outro aparelho, e essa não deve voltar.
    func recuperarGravacoes(de defaults: UserDefaults) async {
        guard !recuperando else { return }
        recuperando = true
        defer { recuperando = false }
        var voltaram = 0
        for rascunho in RascunhoDeGravacaoIOS.todos(em: defaults) where !gravadorCuidaDe(rascunho.id) {
            switch await recuperar(rascunho) {
            case .voltou:
                if !rascunho.descartada { voltaram += 1 }
                RascunhoDeGravacaoIOS.esquecer(rascunho.id, em: defaults)
            case .naoPrecisa:
                RascunhoDeGravacaoIOS.esquecer(rascunho.id, em: defaults)
            case .faltaJuntar:
                avisarPartesSoltas(defaults: defaults)
            case .ficaParaDepois:
                break
            }
        }
        guard voltaram > 0 else { return }
        avisos.mostrar(
            voltaram == 1
                ? "Recuperamos a gravação que não tinha sido concluída"
                : "Recuperamos \(voltaram) gravações que não tinham sido concluídas",
            simbolo: "arrow.uturn.backward.circle.fill", tom: .sucesso
        )
    }

    /// Uma ligação dividiu a gravação e as partes não couberam num arquivo só.
    func avisarPartesSoltas(defaults: UserDefaults) {
        avisos.erro(
            "Falta espaço para juntar as partes da gravação. O áudio está guardado.",
            acao: .init(titulo: "Tentar de novo") { [weak self] in
                Task { await self?.recuperarGravacoes(de: defaults) }
            }
        )
    }

    private enum Recuperacao { case voltou, naoPrecisa, faltaJuntar, ficaParaDepois }

    private func recuperar(_ rascunho: RascunhoDeGravacaoIOS) async -> Recuperacao {
        guard let repositorio else { return .ficaParaDepois }
        let id = ArquivoID(rawValue: rascunho.id)
        do {
            if try await repositorio.cartao(id: id) != nil { return .naoPrecisa }
        } catch {
            return .ficaParaDepois
        }

        let relativa = Armazenamento.caminhoRelativo(id: rascunho.id)
        let microfone = armazenamento.resolver(relativo: relativa)
            .appendingPathComponent(Armazenamento.Nome.microfone)
        let duracao: TimeInterval
        switch await Self.repararEMedir(microfone) {
        case .faltaJuntar: return .faltaJuntar
        case .naoDeuParaLer: return .ficaParaDepois
        case let .duracao(medida): duracao = medida
        }
        let faltaUmPedaco = ContinuacoesDoMicrofone.temIlegivel(em: microfone.deletingLastPathComponent())
        guard duracao >= SessaoGravacao.duracaoMinima || faltaUmPedaco else {
            try? armazenamento.removerGravacao(relativa: relativa)
            return .naoPrecisa
        }
        var arquivo = Arquivo(
            id: id,
            titulo: Self.tituloProvisorio(em: rascunho.criadaEm),
            criadoEm: rascunho.criadaEm,
            duracao: duracao,
            pastaRelativa: relativa,
            espaco: icloud.espaco,
            notas: rascunho.notas + (faltaUmPedaco ? [.pedacoIlegivel(em: duracao)] : [])
        )
        guard rascunho.descartada else { return await acrescentar(arquivo) ? .voltou : .ficaParaDepois }
        arquivo.apagadoEm = .now
        guard (try? await repositorio.salvar(arquivo)) != nil else { return .ficaParaDepois }
        lixeira.insert(CartaoDaConversa(arquivo), at: 0)
        return .voltou
    }

    private enum Medida { case duracao(TimeInterval), faltaJuntar, naoDeuParaLer }

    /// O gravador interrompido deixa o cabeçalho do WAV sem o tamanho e, se
    /// houve uma ligação no meio, o resto do áudio em arquivos à parte. Curto
    /// demais só com certeza: um erro de leitura não é uma gravação vazia.
    private nonisolated static func repararEMedir(_ url: URL) async -> Medida {
        do {
            try ContinuacoesDoMicrofone.juntar(em: url.deletingLastPathComponent())
        } catch {
            return .faltaJuntar
        }
        do {
            _ = try FileManager.default.attributesOfItem(atPath: url.path)
            try ReparoDeWAV.reparar(url)
        } catch let erro as CocoaError where [.fileReadNoSuchFile, .fileNoSuchFile].contains(erro.code) {
            return .duracao(0)
        } catch {
            return .naoDeuParaLer
        }
        return .duracao(SessaoGravacao.duracaoDoMicrofone(em: url) ?? 0)
    }
}
