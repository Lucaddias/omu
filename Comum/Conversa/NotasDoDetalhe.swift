import Foundation
import Observation
import PapagaioCore

/// As notas da conversa aberta: lista, rascunho e edição.
///
/// Duas regras valem sempre. A nota fica presa ao instante do **primeiro
/// caractere**, não ao de quando foi salva; e o que foi digitado nunca se
/// perde: sair da tela guarda o rascunho e a edição que ficaram abertos.
@MainActor
@Observable
final class NotasDoDetalhe {
    private(set) var lista: [NotaDaConversa] = [] {
        didSet { if let etiqueta, !etiquetas.contains(etiqueta) { self.etiqueta = nil } }
    }
    private(set) var carregadas = false

    /// Só as notas com "#etiqueta". `nil`: todas.
    var etiqueta: String?

    /// O texto do campo no alto da seção.
    var rascunho = "" {
        didSet { prenderRascunho(antes: oldValue) }
    }
    /// Onde a nota vai ficar. `nil`: acompanha o áudio até alguém digitar.
    private(set) var instanteDoRascunho: TimeInterval?

    private(set) var emEdicao: UUID?
    var textoEmEdicao = ""

    @ObservationIgnored private let conversa: ArquivoID
    @ObservationIgnored private let loja: any LojaDeConversas
    @ObservationIgnored private let agora: @MainActor () -> TimeInterval
    /// Sobe a cada mudança feita aqui: uma leitura do banco começada antes
    /// dela não pode desfazê-la.
    @ObservationIgnored private(set) var geracao = 0
    @ObservationIgnored private var gravacao: Task<Void, Never>?
    @ObservationIgnored private var naTela = true
    /// A lista mudou, por leitura ou por aqui.
    @ObservationIgnored var aoMudar: @MainActor () -> Void = {}

    init(conversa: ArquivoID, loja: any LojaDeConversas, agora: @escaping @MainActor () -> TimeInterval) {
        self.conversa = conversa
        self.loja = loja
        self.agora = agora
    }

    var visiveis: [NotaDaConversa] {
        guard let etiqueta else { return lista }
        return lista.filter { $0.etiquetas.contains(etiqueta) }
    }

    /// As etiquetas usadas nesta conversa, em ordem alfabética.
    var etiquetas: [String] { Set(lista.flatMap(\.etiquetas)).sorted() }

    var rascunhoVazio: Bool {
        rascunho.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: - Leitura

    /// O que veio do banco, lido quando a lista estava na `geracao` dada. Se
    /// algo mudou aqui depois disso, a lista certa é a que a gravação em
    /// andamento vai devolver.
    func receber(_ notas: [NotaDaConversa], lidasNa geracao: Int) {
        guard geracao == self.geracao, emEdicao == nil else { return }
        let novas = Self.ordenar(notas)
        if !carregadas { carregadas = true }
        guard novas != lista else { return }
        lista = novas
        aoMudar()
    }

    private static func ordenar(_ notas: [NotaDaConversa]) -> [NotaDaConversa] {
        notas.enumerated()
            .sorted { $0.element.start == $1.element.start ? $0.offset < $1.offset : $0.element.start < $1.element.start }
            .map(\.element)
    }

    // MARK: - Rascunho

    private func prenderRascunho(antes: String) {
        if rascunho.isEmpty {
            if !antes.isEmpty { instanteDoRascunho = nil }
        } else if instanteDoRascunho == nil {
            instanteDoRascunho = agora()
        }
    }

    /// "Anotar aqui": a nota é desta fala, esteja o áudio onde estiver.
    func anotar(em instante: TimeInterval) {
        guardarRascunho()
        instanteDoRascunho = instante
    }

    /// Desiste do instante escolhido em "Anotar aqui".
    func soltarInstante() {
        if rascunho.isEmpty { instanteDoRascunho = nil }
    }

    @discardableResult
    func guardarRascunho() -> UUID? {
        let texto = rascunho.trimmingCharacters(in: .whitespacesAndNewlines)
        defer {
            if !rascunho.isEmpty { rascunho = "" }
            instanteDoRascunho = nil
        }
        guard !texto.isEmpty else { return nil }
        let nota = NotaDaConversa(texto: texto, start: max(0, instanteDoRascunho ?? agora()))
        inserir(nota)
        gravar([nota])
        return nota.id
    }

    /// Guarda o ponto do áudio, sem texto: "volto aqui depois".
    func marcarMomento() {
        let nota = NotaDaConversa(texto: "", start: max(0, instanteDoRascunho ?? agora()), tipo: .marcador)
        instanteDoRascunho = nil
        inserir(nota)
        gravar([nota])
    }

    private func inserir(_ nota: NotaDaConversa) {
        // Com um filtro que ela não passa, a nota sumiria ao entrar.
        if let etiqueta, !nota.etiquetas.contains(etiqueta) { self.etiqueta = nil }
        lista.insert(nota, at: lista.firstIndex { $0.start > nota.start } ?? lista.count)
    }

    // MARK: - Edição

    func editar(_ nota: NotaDaConversa) {
        guard emEdicao != nota.id else { return }
        confirmarEdicao()
        textoEmEdicao = nota.texto
        emEdicao = nota.id
    }

    /// Mantém o instante. Texto vazio só descarta a edição: apagar tem botão
    /// próprio, com volta.
    func confirmarEdicao() {
        guard let id = emEdicao else { return }
        emEdicao = nil
        let limpo = textoEmEdicao.trimmingCharacters(in: .whitespacesAndNewlines)
        textoEmEdicao = ""
        guard !limpo.isEmpty, let indice = lista.firstIndex(where: { $0.id == id }), lista[indice].texto != limpo
        else { return }
        lista[indice].texto = limpo
        gravar([lista[indice]])
    }

    func apagar(_ nota: NotaDaConversa) {
        if emEdicao == nota.id {
            emEdicao = nil
            textoEmEdicao = ""
        }
        guard lista.contains(where: { $0.id == nota.id }) else { return }
        lista.removeAll { $0.id == nota.id }
        gravar(apagando: [nota.id])
        loja.avisar("Nota apagada".localized, simbolo: "trash.fill") { [self] in devolver(nota) }
    }

    /// Desfazer vale mesmo depois de sair da tela. Aí a conversa pode ter sido
    /// reaberta por cima, e é a revisão nova que avisa aquela tela.
    private func devolver(_ nota: NotaDaConversa) {
        if naTela { inserir(nota) }
        gravar([nota])
        guard !naTela else { return }
        Task {
            await gravacao?.value
            await loja.reler(conversa)
        }
    }

    // MARK: - Gravação

    func entrar() { naTela = true }

    /// Ao sair, o que ficou aberto vira nota.
    func sair() {
        finalizar()
        naTela = false
    }

    func finalizar() {
        confirmarEdicao()
        guardarRascunho()
    }

    /// Só o que mudou aqui: a mesma conversa pode estar aberta na outra aba, ou
    /// ter recebido uma nota de outro aparelho. Uma gravação espera a anterior,
    /// para a última sempre vencer.
    private func gravar(_ notas: [NotaDaConversa] = [], apagando: Set<UUID> = []) {
        geracao += 1
        let minha = geracao
        aoMudar()
        let anterior = gravacao
        gravacao = Task { [weak self, loja, conversa] in
            await anterior?.value
            let salvas = await loja.mudarNotas(de: conversa, gravando: notas, apagando: apagando)
            self?.conciliar(salvas, gravadasNa: minha)
        }
    }

    /// O banco pode ter notas que esta tela ainda não conhecia.
    private func conciliar(_ salvas: [NotaDaConversa]?, gravadasNa minha: Int) {
        carregadas = true
        guard let salvas, minha == geracao else { return }
        // Uma leitura começada antes desta gravação ainda não tem a nota.
        geracao += 1
        guard emEdicao == nil, salvas != lista else { return }
        lista = salvas
        aoMudar()
    }

    /// Para os testes: espera o que já foi pedido chegar ao banco.
    func esperarGravacao() async {
        await gravacao?.value
    }
}

extension NotaDaConversa {
    /// "#prazo" no meio do texto agrupa as notas sem abrir campo nenhum.
    var etiquetas: [String] {
        texto.split(whereSeparator: \.isWhitespace)
            .filter { $0.hasPrefix("#") }
            .map { $0.dropFirst().trimmingCharacters(in: .punctuationCharacters).lowercased() }
            .filter { !$0.isEmpty }
    }
}
