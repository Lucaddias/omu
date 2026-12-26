import AVFoundation
import Foundation
import OSLog
import PapagaioCore
import UIKit

/// O lado do iPhone da conversa com o Apple Watch: recebe o áudio, guarda na biblioteca e devolve em que pé está e,
/// no fim, o texto.
///
/// Duas regras valem sempre. O relógio só ouve "salva" depois de a conversa estar no banco, porque é isso que o
/// autoriza a apagar o áudio dele. E um áudio repetido nunca vira outra conversa, nem ressuscita uma apagada.
@MainActor
final class RelogioIOS {
    /// O que o relógio já sabe de cada conversa que veio dele.
    struct Registro: Codable, Equatable {
        struct Item: Codable, Equatable {
            /// Um resumo do que foi dito por último: enquanto ele não muda, não há o que mandar.
            var assinatura: String
            var revisao: Int
            var entregue: Bool
        }

        var ultimaRevisao = 0
        var conversas: [UUID: Item] = [:]
        var apagadas: Set<UUID> = []
    }

    /// O relógio guarda as 20 últimas. A folga cobre as que ainda estão a caminho.
    private static let lembradas = 40
    private static let apagada = "apagada"
    private static let logger = Logger(subsystem: "com.papagaio.Papagaio", category: "relogio")

    private let defaults: UserDefaults
    private let armazenamento: Armazenamento
    private let icloud: ICloudPessoalIOS
    private let biblioteca: BibliotecaIOS
    private let processador: ProcessadorIOS
    private let transporte: any TransporteDoRelogio
    private let caixa: CaixaDeAudioDoRelogio
    private let correio: CorreioDoRelogio
    private let urlDoRegistro: URL

    private var repositorio: SwiftDataRepository?
    private var registro: Registro
    private var recebendo = false
    private var receberDeNovo = false
    private var folego: UIBackgroundTaskIdentifier = .invalid
    private var disponivelAntes = false

    /// O que falta dizer, na ordem em que mudou.
    private var porDizer: [UUID] = []
    /// Mesmo que nada tenha mudado: o relógio perguntou, ou acabou de mandar o áudio.
    private var querOuvirDeNovo: Set<UUID> = []
    private var dizendo: Task<Void, Never>?

    /// O iOS pode abrir o app só para entregar um arquivo, sem janela nem biblioteca.
    var abrirSeNecessario: @MainActor () async -> Bool = { true }

    init(
        ambiente: AmbienteOmuIOS, armazenamento: Armazenamento, icloud: ICloudPessoalIOS, biblioteca: BibliotecaIOS,
        processador: ProcessadorIOS, transporte: (any TransporteDoRelogio)? = nil
    ) {
        defaults = ambiente.defaults
        self.armazenamento = armazenamento
        self.icloud = icloud
        self.biblioteca = biblioteca
        self.processador = processador
        let pasta = ambiente.raiz.appending(path: "Relogio", directoryHint: .isDirectory)
        let caixa = CaixaDeAudioDoRelogio(raiz: pasta.appending(path: "Audios", directoryHint: .isDirectory))
        let correio = CorreioDoRelogio(raiz: pasta.appending(path: "Correio", directoryHint: .isDirectory))
        self.caixa = caixa
        self.correio = correio
        urlDoRegistro = pasta.appending(path: "registro.json")
        registro = (try? Data(contentsOf: urlDoRegistro)).flatMap { try? JSONDecoder().decode(Registro.self, from: $0) } ?? Registro()
        self.transporte = transporte ?? TransporteWatchConnectivity(
            raiz: pasta, receberAudio: caixa.receber, receberMensagem: correio.receber
        )
        self.transporte.aoChegar = { [weak self] in Task { await self?.receber() } }
        self.transporte.aoMudar = { [weak self] in self?.conexaoMudou() }
    }

    func conectar(_ repositorio: SwiftDataRepository) { self.repositorio = repositorio }

    /// No lançamento, com janela ou sem: é nele que o sistema entrega o que chegou com o app fechado.
    func ativar() {
        transporte.ativar()
        disponivelAntes = transporte.disponivel
    }

    private func conexaoMudou() {
        let agora = transporte.disponivel
        defer { disponivelAntes = agora }
        guard agora, !disponivelAntes else { return }
        Task { await receber() }
    }

    // MARK: - O que chega

    /// Lê a caixa de áudios e o correio. Um áudio só sai da caixa depois de a conversa estar salva.
    func receber() async {
        guard !recebendo else {
            receberDeNovo = true
            return
        }
        recebendo = true
        pedirFolego()
        repeat {
            receberDeNovo = false
            guard await abrirSeNecessario(), let repositorio else { break }
            for entrada in caixa.listar() { await importar(entrada, em: repositorio) }
            responder()
            for (id, item) in registro.conversas where !item.entregue { avisar(id) }
            await dizendo?.value
        } while receberDeNovo
        recebendo = false
        soltarFolego()
    }

    private func importar(_ entrada: CaixaDeAudioDoRelogio.Entrada, em repositorio: SwiftDataRepository) async {
        let gravacao = entrada.gravacao
        let id = ArquivoID(rawValue: gravacao.id)
        do {
            // Já veio antes, mesmo que a pessoa a tenha apagado depois.
            if try await repositorio.cartao(id: id) != nil || registro.apagadas.contains(gravacao.id) {
                try? caixa.retirar(gravacao.id)
                return avisar(gravacao.id, mesmoSemMudar: true)
            }
            let resultado = try await ImportadorAudio(armazenamento: armazenamento).importar(de: entrada.audio, id: gravacao.id)
            // Antes de guardar: a transcrição começa na mesma hora, e a situação dela já interessa ao relógio.
            registro.conversas[gravacao.id] = .init(assinatura: "", revisao: 0, entregue: false)
            guard await biblioteca.guardarDoRelogio(Arquivo(
                id: id, titulo: BibliotecaIOS.tituloProvisorio(em: gravacao.criadaEm), criadoEm: gravacao.criadaEm,
                duracao: resultado.duracao, pastaRelativa: resultado.pastaRelativa, espaco: icloud.espaco,
                notas: gravacao.marcas.map {
                    NotaDaConversa(id: $0.id, texto: "", start: min(max(0, $0.instante), resultado.duracao), tipo: .marcador)
                }
            )) else {
                registro.conversas[gravacao.id] = nil
                return
            }
            guardarRegistro()
            try? caixa.retirar(gravacao.id)
            avisar(gravacao.id, mesmoSemMudar: true)
        } catch where Self.audioInvalido(error) {
            // O áudio não abre, e não vai abrir na próxima vez. A cópia do relógio continua lá.
            Self.logger.error("áudio do relógio não abre: \(error.localizedDescription, privacy: .public)")
            try? caixa.retirar(gravacao.id)
            mandar(gravacao.id, .importacaoFalhou("O iPhone não conseguiu abrir este áudio."), assinatura: nil)
        } catch {
            // Banco ocupado, disco cheio: fica na caixa para a próxima.
            Self.logger.error("áudio do relógio fica para depois: \(error.localizedDescription, privacy: .public)")
        }
    }

    private static func audioInvalido(_ erro: any Error) -> Bool {
        if erro is ErroCaptura { return true }
        guard let erroAV = erro as? AVError else { return false }
        switch erroAV.code {
        case .outOfMemory, .diskFull, .mediaServicesWereReset, .operationCancelled:
            return false
        default:
            return true
        }
    }

    /// O relógio pergunta pelas conversas que ele mostra.
    private func responder() {
        for mensagem in correio.retirar() {
            guard case let .consultar(ids) = mensagem else { continue }
            for id in ids { avisar(id, mesmoSemMudar: true) }
        }
    }

    // MARK: - O que o relógio precisa saber

    /// A situação, o texto, o título, os nomes ou a existência de uma conversa mudou.
    func mudou(_ id: ArquivoID) {
        if registro.conversas[id.rawValue] != nil { avisar(id.rawValue) }
    }

    func restaurada(_ id: ArquivoID) {
        guard registro.apagadas.remove(id.rawValue) != nil else { return }
        guardarRegistro()
        avisar(id.rawValue, mesmoSemMudar: true)
    }

    /// Outro aparelho pode ter mudado ou apagado alguma.
    func conferirTodas() {
        for id in registro.conversas.keys { avisar(id) }
    }

    /// Para os testes.
    func esperarAvisos() async { await dizendo?.value }

    /// Uma por vez, e sempre com o que vale na hora de mandar: duas leituras ao mesmo tempo chegariam trocadas.
    private func avisar(_ id: UUID, mesmoSemMudar: Bool = false) {
        if mesmoSemMudar { querOuvirDeNovo.insert(id) }
        if !porDizer.contains(id) { porDizer.append(id) }
        guard dizendo == nil else { return }
        dizendo = Task {
            while !porDizer.isEmpty { await dizer(porDizer.removeFirst()) }
            dizendo = nil
        }
    }

    private func dizer(_ id: UUID) async {
        let conversa = ArquivoID(rawValue: id)
        let deNovo = querOuvirDeNovo.remove(id) != nil
        // Sem conseguir ler o banco não se sabe de nada: dizer "apagada" faria o relógio jogar fora o que tem.
        guard let repositorio, let achada = try? await repositorio.existente(conversa) else { return }
        guard case let .cartao(cartao) = achada else {
            // Sumir sem passar pela lixeira não é apagar: sair do iCloud esvazia o banco. Só repete o que já se sabia.
            if deNovo, registro.apagadas.contains(id) { mandar(id, .apagada, assinatura: Self.apagada) }
            return
        }
        guard cartao.apagadoEm == nil else {
            registro.apagadas.insert(id)
            let anterior = registro.conversas[id]
            if deNovo || anterior?.assinatura != Self.apagada || anterior?.entregue == false {
                mandar(id, .apagada, assinatura: Self.apagada)
            }
            return
        }
        let situacao = situacao(de: cartao)
        let nomes = situacao == .pronta ? NomesDasVozes.nomes(de: conversa, em: defaults) : [:]
        let assinatura = [
            String(describing: situacao), cartao.titulo, cartao.temResumo ? "resumo" : "",
            nomes.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ","),
        ].joined(separator: "|")
        let anterior = registro.conversas[id]
        guard deNovo || anterior?.assinatura != assinatura || anterior?.entregue == false else { return }
        mandar(id, .salva(situacao, situacao == .pronta ? await texto(de: cartao, nomes: nomes, em: repositorio) : nil), assinatura: assinatura)
    }

    private func situacao(de cartao: CartaoDaConversa) -> SituacaoDoRelogio {
        if let fase = processador.fases[cartao.id], fase != .naFila { return .transcrevendo }
        if let falha = processador.falhas[cartao.id], !falha.ehDoResumo { return .falhou(falha.paraORelogio) }
        if cartao.foiTranscrita || cartao.temTranscricao || cartao.temResumo { return .pronta }
        return processador.pausadoEmSegundoPlano ? .abrirNoIPhone : .noIPhone
    }

    private func texto(
        de cartao: CartaoDaConversa, nomes: [String: String], em repositorio: SwiftDataRepository
    ) async -> ConversaNoRelogio {
        let arquivo = try? await repositorio.buscarCompleto(id: cartao.id)
        let transcricao = TranscricaoParaLer.montar(arquivo?.trechos ?? [], importada: false)
        let resumo = arquivo?.resumo?.visaoGeral.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return ConversaNoRelogio(
            titulo: cartao.titulo,
            falas: transcricao.falas.map { fala in
                FalaNoRelogio(
                    texto: fala.texto, voz: fala.voz.map { NomesDasVozes.nome(de: $0, em: nomes) },
                    ordemDaVoz: fala.voz?.ordem, inicio: fala.inicio
                )
            },
            resumo: resumo.isEmpty ? nil : resumo
        )
    }

    // MARK: - Mandar

    /// Sem `assinatura`, a conversa não existe aqui, e não há o que lembrar dela.
    private func mandar(_ id: UUID, _ conteudo: AtualizacaoDoIPhone.Conteudo, assinatura: String?) {
        // Pelo relógio, e não de um em um: reinstalado, o app recomeçaria do zero, e o relógio ignora o que é velho.
        registro.ultimaRevisao = max(registro.ultimaRevisao + 1, Int(Date.now.timeIntervalSince1970 * 1_000))
        let revisao = registro.ultimaRevisao
        var entregue = false
        do {
            try transporte.enviar(.atualizar(AtualizacaoDoIPhone(id: id, revisao: revisao, conteudo: conteudo)), envio: UUID())
            entregue = true
        } catch {
            Self.logger.notice("o relógio saberá depois: \(error.localizedDescription, privacy: .public)")
        }
        registro.conversas[id] = assinatura.map { .init(assinatura: $0, revisao: revisao, entregue: entregue) }
        if registro.conversas.count > Self.lembradas {
            let antigas = registro.conversas.sorted { $0.value.revisao < $1.value.revisao }.prefix(registro.conversas.count - Self.lembradas)
            for (antiga, _) in antigas { registro.conversas[antiga] = nil }
        }
        guardarRegistro()
    }

    private func guardarRegistro() {
        do {
            try FileManager.default.createDirectory(at: urlDoRegistro.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(registro).write(to: urlDoRegistro, options: .atomic)
        } catch {
            Self.logger.error("registro do relógio não salvo: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Segundo plano

    private func pedirFolego() {
        guard folego == .invalid else { return }
        folego = UIApplication.shared.beginBackgroundTask(withName: "Gravação do relógio") { [weak self] in
            MainActor.assumeIsolated { self?.soltarFolego() }
        }
    }

    private func soltarFolego() {
        guard folego != .invalid else { return }
        UIApplication.shared.endBackgroundTask(folego)
        folego = .invalid
    }
}

private enum Existente {
    case cartao(CartaoDaConversa), nenhuma
}

private extension SwiftDataRepository {
    /// Separa "não existe" de "não deu para ler".
    func existente(_ id: ArquivoID) async throws -> Existente {
        try await cartao(id: id).map(Existente.cartao) ?? .nenhuma
    }
}

private extension FalhaDoProcessamento {
    /// No pulso, o que fazer cabe numa frase, e quase sempre é no iPhone.
    var paraORelogio: String {
        switch self {
        case .semPermissaoDeFala: "O áudio está salvo. Permita o Reconhecimento de Fala no iPhone."
        case .idiomaIndisponivel: "O áudio está salvo. Escolha quem transcreve nos Ajustes do Ōmu no iPhone."
        case .faltaModelo: "O áudio está salvo. Baixe o Whisper nos Ajustes do Ōmu no iPhone."
        case .audioAusente: "O áudio não está mais no iPhone."
        case .resumo, .outra: "O áudio está salvo. Abra o Ōmu no iPhone e tente de novo por lá."
        }
    }
}
