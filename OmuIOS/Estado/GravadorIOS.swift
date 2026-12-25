import Foundation
import Observation
import PapagaioCore

/// O que o gravador precisa de uma sessão de captura. A de verdade é a
/// `SessaoGravacao` do núcleo; os testes usam uma simulada.
@MainActor
protocol SessaoDeGravacaoIOS: AnyObject {
    var id: UUID { get }
    var tempoDecorrido: TimeInterval { get }
    var nivelNormalizado: Float { get }
    /// O microfone está mesmo gravando neste instante.
    var gravandoAgora: Bool { get }
    var aoTranscreverAoVivo: (@MainActor @Sendable (String) -> Void)? { get set }
    var aoInterromper: (@MainActor @Sendable (CapturaIOS.Interrupcao) -> Void)? { get set }
    var aoRetomarSozinha: (@MainActor @Sendable () -> Void)? { get set }

    func iniciar() async throws
    /// Enquanto `iniciar()` espera: ele não chega a gravar nada.
    func desistir()
    func pausar() async
    func continuar() async
    @discardableResult
    func retomarDepoisDaInterrupcao() async -> Bool
    func parar() async -> SessaoGravacao.Resultado
    func descartar() async
}

extension SessaoGravacao: SessaoDeGravacaoIOS {
    var nivelNormalizado: Float { nivelMicrofone.normalizado }
}

/// Nível da voz, publicado ~20 vezes por segundo. Fica num objeto só dele
/// para que apenas o orbe seja redesenhado nesse ritmo, e não o app inteiro.
@MainActor
@Observable
final class MedidorDeVozIOS {
    private(set) var nivel: Float = 0

    func registrar(_ alvo: Float) {
        // Sobe rápido e desce devagar, como um medidor de verdade.
        let fator: Float = alvo >= nivel ? 0.62 : 0.24
        nivel += (alvo - nivel) * fator
    }

    func zerar() {
        nivel = 0
    }
}

/// Uma gravação que terminou e ainda precisa virar conversa na biblioteca.
struct GravacaoConcluida: Sendable {
    let id: UUID
    let pastaRelativa: String
    let criadaEm: Date
    let duracao: TimeInterval
    let usavaFones: Bool
    let notas: [NotaDaConversa]
    let avisos: [String]
    /// Uma ligação dividiu o áudio e as partes ainda não viraram um arquivo
    /// só. Está tudo no disco, mas falta algo para ouvir e transcrever.
    var partesPorJuntar = false
}

/// A gravação em curso, do toque no botão até o áudio fechado em disco.
@MainActor
@Observable
final class GravadorIOS {
    enum Estado: Equatable {
        case parado
        /// Pedindo permissão e ligando o microfone.
        case iniciando
        case gravando
        case pausado
        /// O sistema tomou o microfone. O que foi gravado está em disco.
        case interrompido(CapturaIOS.Interrupcao)
        /// Fechando o arquivo; toques repetidos são ignorados.
        case encerrando
    }

    enum Falha: Equatable {
        case semPermissao
        case semEspaco
        case outra(String)
    }

    private(set) var estado: Estado = .parado
    private(set) var falha: Falha?
    /// Segundos inteiros. Só muda uma vez por segundo, então pode ser lido
    /// pela barra e pelo relógio sem redesenhar a tela a cada medição.
    private(set) var segundos = 0
    private(set) var notas: [NotaDaConversa] = []
    /// Últimas palavras reconhecidas ao vivo.
    private(set) var previa = ""
    /// O microfone pode estar coberto: não chegou som nenhum desde o começo,
    /// ou parou de chegar há muito tempo. Pausa normal de conversa não conta.
    private(set) var semSom = false
    let medidor = MedidorDeVozIOS()

    /// Com o app em segundo plano ninguém vê o orbe: a medição desacelera.
    var emPrimeiroPlano = true

    /// Há uma gravação aberta, mesmo pausada ou interrompida.
    var emCurso: Bool {
        switch estado {
        case .gravando, .pausado, .interrompido, .encerrando: true
        case .parado, .iniciando: false
        }
    }

    var captando: Bool { estado == .gravando }

    /// Posição exata do áudio, para ancorar notas. Não é observável.
    var tempoExato: TimeInterval { sessao?.tempoDecorrido ?? 0 }

    /// A gravação aberta agora, ou que ainda está virando conversa: ninguém
    /// mais pode mexer nela.
    func cuidaDe(_ id: UUID) -> Bool { sessao?.id == id || salvando == id }
    var idEmCurso: UUID? { sessao?.id }

    @ObservationIgnored private let criarSessao: @MainActor () -> any SessaoDeGravacaoIOS
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var sessao: (any SessaoDeGravacaoIOS)?
    @ObservationIgnored private var sessaoAbrindo: (any SessaoDeGravacaoIOS)?
    @ObservationIgnored private var salvando: UUID?
    @ObservationIgnored private var medicao: Task<Void, Never>?
    /// Cada toque em Gravar é uma tentativa. Quem desistiu enquanto a
    /// permissão era pedida não pode ver a gravação começar depois.
    @ObservationIgnored private var tentativa = 0
    @ObservationIgnored private var abertura: Task<Bool, Never>?
    @ObservationIgnored private var inicio = Date.now
    @ObservationIgnored private var ultimoSom: ContinuousClock.Instant = .now
    @ObservationIgnored private var jaOuviuAlgo = false
    @ObservationIgnored private var vaiDescartar = false

    private static let limiarDeSom: Float = 0.03
    private static let silencioNoComeco: Duration = .seconds(8)
    private static let silencioNoMeio: Duration = .seconds(60)

    init(defaults: UserDefaults, criarSessao: @escaping @MainActor () -> any SessaoDeGravacaoIOS) {
        self.defaults = defaults
        self.criarSessao = criarSessao
    }

    // MARK: - Ciclo da gravação

    /// Começa já: o estado muda antes de esta chamada voltar, para a tela que
    /// abre em seguida nascer com a bola, e não com o botão de gravar.
    @discardableResult
    func comecar() -> Task<Bool, Never>? {
        guard estado == .parado else { return nil }
        estado = .iniciando
        falha = nil
        notas = []
        previa = ""
        semSom = false
        segundos = 0
        medidor.zerar()

        tentativa += 1
        let minha = tentativa
        let anterior = abertura
        let nova = Task {
            // Desfazer a anterior desliga a sessão de áudio, que é uma só.
            _ = await anterior?.value
            return await abrir(tentativa: minha)
        }
        abertura = nova
        return nova
    }

    @discardableResult
    func iniciar() async -> Bool {
        await comecar()?.value ?? false
    }

    private func aindaVale(_ numero: Int) -> Bool {
        tentativa == numero && estado == .iniciando
    }

    private func abrir(tentativa numero: Int) async -> Bool {
        guard aindaVale(numero) else { return false }
        let nova = criarSessao()
        nova.aoTranscreverAoVivo = { [weak self, weak nova] texto in
            guard let self, let nova, self.sessao === nova else { return }
            self.previa = texto
        }
        nova.aoInterromper = { [weak self, weak nova] motivo in
            guard let self, let nova, self.sessao === nova, self.emCurso, self.estado != .encerrando else { return }
            // Fica na conversa: quem ler a transcrição depois precisa saber
            // por que falta um pedaço ali.
            if self.estado != .interrompido(motivo) {
                self.acrescentar(NotaDaConversa(
                    texto: Self.marca(da: motivo), start: max(0, nova.tempoDecorrido), tipo: .marcador
                ))
            }
            self.estado = .interrompido(motivo)
            self.medidor.zerar()
            self.semSom = false
        }
        nova.aoRetomarSozinha = { [weak self, weak nova] in
            guard let self, let nova, self.sessao === nova, nova.gravandoAgora,
                  case .interrompido = self.estado
            else { return }
            self.ultimoSom = .now
            self.estado = .gravando
        }

        sessaoAbrindo = nova
        defer { sessaoAbrindo = nil }
        do {
            try await nova.iniciar()
        } catch {
            guard aindaVale(numero) else { return false }
            estado = .parado
            falha = switch error {
            case ErroCaptura.semPermissaoMicrofone: .semPermissao
            case ErroCaptura.semEspaco: .semEspaco
            default: .outra(error.localizedDescription)
            }
            return false
        }
        guard aindaVale(numero) else {
            await nova.descartar()
            return false
        }
        sessao = nova
        inicio = .now
        ultimoSom = .now
        jaOuviuAlgo = false
        vaiDescartar = false
        estado = .gravando
        RascunhoDeGravacaoIOS(id: nova.id, criadaEm: inicio, notas: []).guardar(em: defaults)
        medir()
        return true
    }

    func pausar() async {
        guard estado == .gravando, let sessao else { return }
        estado = .pausado
        semSom = false
        medidor.zerar()
        await sessao.pausar()
    }

    func retomar() async {
        guard let sessao else { return }
        switch estado {
        case .pausado:
            await sessao.continuar()
        case .interrompido:
            await sessao.retomarDepoisDaInterrupcao()
        default:
            return
        }
        // Uma ligação pode ter chegado enquanto o microfone voltava: dizer
        // "Gravando" sem gravar é o pior erro desta tela.
        guard sessao.gravandoAgora, estado != .encerrando else { return }
        ultimoSom = .now
        estado = .gravando
    }

    /// Fecha o áudio. `nil` quando a gravação foi curta demais para guardar.
    func concluir() async -> GravacaoConcluida? {
        guard emCurso, estado != .encerrando, let sessao else { return nil }
        estado = .encerrando
        pararDeMedir()
        let resultado = await sessao.parar()
        if resultado.faltaUmPedaco { acrescentar(.pedacoIlegivel(em: resultado.duracao)) }
        let concluida = GravacaoConcluida(
            id: resultado.id,
            pastaRelativa: resultado.pastaRelativa,
            criadaEm: inicio,
            duracao: resultado.duracao,
            usavaFones: resultado.usavaFones,
            // Uma nota escrita no último instante não pode apontar para
            // depois do fim do áudio.
            notas: notas.map { nota in
                var ajustada = nota
                ajustada.start = min(nota.start, resultado.duracao)
                return ajustada
            },
            avisos: resultado.avisos,
            partesPorJuntar: resultado.partesPorJuntar
        )
        salvando = resultado.id
        limpar()
        guard resultado.duracao >= SessaoGravacao.duracaoMinima || resultado.partesPorJuntar || resultado.faltaUmPedaco
        else {
            salvando = nil
            RascunhoDeGravacaoIOS.esquecer(resultado.id, em: defaults)
            return nil
        }
        return concluida
    }

    /// Fechou a tela antes de o microfone abrir. Não espera nada: a partir
    /// daqui nenhum instante é gravado.
    func desistirDeAbrir() {
        guard estado == .iniciando else { return }
        estado = .parado
        sessaoAbrindo?.desistir()
    }

    func descartar() async {
        guard estado != .iniciando else { return desistirDeAbrir() }
        guard emCurso, estado != .encerrando, let sessao else { return }
        estado = .encerrando
        pararDeMedir()
        await sessao.descartar()
        limpar()
        RascunhoDeGravacaoIOS.esquecer(sessao.id, em: defaults)
    }

    /// A conversa entrou no banco (e o rascunho não serve mais) ou não entrou,
    /// e aí a recuperação é que cuida dela.
    func terminouDeSalvar(_ id: UUID, deuCerto: Bool) {
        if salvando == id { salvando = nil }
        if deuCerto { RascunhoDeGravacaoIOS.esquecer(id, em: defaults) }
    }

    // MARK: - Notas

    /// `momento` é o tempo capturado quando a pessoa começou a digitar.
    func anotar(_ texto: String, em momento: TimeInterval) {
        let limpo = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard emCurso, !limpo.isEmpty else { return }
        acrescentar(NotaDaConversa(texto: limpo, start: max(0, momento)))
    }

    /// Um toque, sem digitar: guarda o instante para voltar depois.
    @discardableResult
    func marcarMomento() -> NotaDaConversa? {
        guard emCurso else { return nil }
        let marcador = NotaDaConversa(texto: "", start: max(0, tempoExato), tipo: .marcador)
        acrescentar(marcador)
        return marcador
    }

    func removerNota(_ id: UUID) {
        notas.removeAll { $0.id == id }
        guardarRascunho()
    }

    private func acrescentar(_ nota: NotaDaConversa) {
        let indice = notas.firstIndex { $0.start > nota.start } ?? notas.count
        notas.insert(nota, at: indice)
        guardarRascunho()
    }

    private func guardarRascunho() {
        guard let sessao else { return }
        RascunhoDeGravacaoIOS(
            id: sessao.id, criadaEm: inicio, notas: notas, descartada: vaiDescartar
        ).guardar(em: defaults)
    }

    /// Antes de fechar o áudio de uma gravação descartada: se algo falhar no
    /// caminho, ela volta para a lixeira, e não para a lista.
    func marcarDescarte() {
        vaiDescartar = true
        guardarRascunho()
    }

    private static func marca(da interrupcao: CapturaIOS.Interrupcao) -> String {
        switch interrupcao {
        case .ligacaoOuOutroApp: "Gravação interrompida aqui por uma ligação ou outro app"
        case .microfoneIndisponivel: "O microfone ficou indisponível aqui"
        case .servicoDeAudioReiniciado: "O iPhone reiniciou o áudio aqui"
        case .semEspaco: "A gravação parou aqui por falta de espaço"
        }
    }

    // MARK: - Medição

    private func medir() {
        medicao?.cancel()
        medicao = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, let sessao = self.sessao else { return }
                let agora = Int(sessao.tempoDecorrido)
                if agora != self.segundos { self.segundos = agora }

                if self.estado == .gravando {
                    let nivel = sessao.nivelNormalizado
                    if nivel > Self.limiarDeSom {
                        self.ultimoSom = .now
                        self.jaOuviuAlgo = true
                    }
                    let limite = self.jaOuviuAlgo ? Self.silencioNoMeio : Self.silencioNoComeco
                    let calado = ContinuousClock.now - self.ultimoSom > limite
                    if calado != self.semSom { self.semSom = calado }
                    if self.emPrimeiroPlano { self.medidor.registrar(nivel) }
                }
                let ativo = self.emPrimeiroPlano && self.estado == .gravando
                try? await Task.sleep(for: ativo ? .milliseconds(50) : .milliseconds(400))
            }
        }
    }

    private func pararDeMedir() {
        medicao?.cancel()
        medicao = nil
    }

    /// A prévia fica até a próxima: a tela ainda está fechando.
    private func limpar() {
        sessao = nil
        notas = []
        semSom = false
        segundos = 0
        medidor.zerar()
        estado = .parado
    }
}

extension NotaDaConversa {
    /// Quem ler a transcrição precisa saber que a conversa continuava.
    static func pedacoIlegivel(em instante: TimeInterval) -> NotaDaConversa {
        NotaDaConversa(
            texto: "Um pedaço desta gravação não pôde ser lido e não está no áudio", start: instante, critica: true
        )
    }
}

/// O que se perderia se o app fosse encerrado no meio da gravação. O áudio
/// já está em disco; daqui saem as notas e a hora de início.
///
/// Um por gravação: quem reabre o app e já sai gravando não pode apagar o
/// rastro da que ficou pela metade.
struct RascunhoDeGravacaoIOS: Codable, Equatable {
    private static let chave = "omu.ios.gravacoesEmCurso"

    let id: UUID
    let criadaEm: Date
    let notas: [NotaDaConversa]
    var descartada = false

    func guardar(em defaults: UserDefaults) {
        Self.gravar(Self.todos(em: defaults).filter { $0.id != id } + [self], em: defaults)
    }

    static func todos(em defaults: UserDefaults) -> [RascunhoDeGravacaoIOS] {
        defaults.data(forKey: chave).flatMap { try? JSONDecoder().decode([Self].self, from: $0) } ?? []
    }

    static func esquecer(_ id: UUID, em defaults: UserDefaults) {
        gravar(todos(em: defaults).filter { $0.id != id }, em: defaults)
    }

    private static func gravar(_ rascunhos: [Self], em defaults: UserDefaults) {
        guard !rascunhos.isEmpty else {
            defaults.removeObject(forKey: chave)
            return
        }
        guard let dados = try? JSONEncoder().encode(rascunhos) else { return }
        defaults.set(dados, forKey: chave)
    }
}
