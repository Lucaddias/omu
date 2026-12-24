import Foundation
import Observation
import PapagaioCore

/// Camada de equipes e troca de espaço do iOS.
///
/// Reaproveita do Mac, sem copiar: `ServicoDeEquipesCloudKit` (entrar por
/// código), `SincronizadorDaBibliotecaCloudKit` (baixar/enviar conversas) e
/// `EquipesDoUsuario` (lista persistida em `UserDefaults`, mesma chave e
/// formato do Mac).
///
/// As conversas de equipe são somente leitura na UI; `enviar(_:)` existe para
/// a etapa seguinte e grava o JSON compatível do Mac na zona da equipe.
@MainActor
@Observable
final class EquipesIOS {
    private static let chaveDoEspacoAtivo = "omu.ios.espacoAtivo"

    private(set) var equipes: [EquipeDisponivel]
    /// `nil` = espaço Pessoal. Lembrado entre aberturas pelo `id` da equipe.
    private(set) var espacoAtivo: EquipeDisponivel?
    /// Conversas do espaço ativo, quando ele é uma equipe.
    private(set) var conversasDaEquipe: [Arquivo] = [] {
        didSet { cartoes = conversasDaEquipe.map(CartaoDaConversa.init) }
    }
    /// As mesmas conversas, na forma que a lista usa.
    private(set) var cartoes: [CartaoDaConversa] = []
    private(set) var carregando = false
    var erro: String?

    @ObservationIgnored private let defaults: UserDefaults
    // Criados sob demanda: `CKContainer` só deve ser tocado quando a pessoa
    // realmente usa equipes (e já com a entitlement do iCloud ativa).
    @ObservationIgnored private var servicoCache: ServicoDeEquipesCloudKit?
    @ObservationIgnored private var sincronizadorCache: SincronizadorDaBibliotecaCloudKit?
    /// Invalida downloads em andamento quando o espaço muda.
    @ObservationIgnored private var geracao = UUID()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let salvas = EquipesDoUsuario.carregar(em: defaults)
        equipes = salvas
        if let id = defaults.string(forKey: Self.chaveDoEspacoAtivo) {
            espacoAtivo = salvas.first { $0.id == id }
        }
    }

    private var servico: ServicoDeEquipesCloudKit {
        if let servicoCache { return servicoCache }
        let novo = ServicoDeEquipesCloudKit()
        servicoCache = novo
        return novo
    }

    private var sincronizador: SincronizadorDaBibliotecaCloudKit {
        if let sincronizadorCache { return sincronizadorCache }
        let novo = SincronizadorDaBibliotecaCloudKit()
        sincronizadorCache = novo
        return novo
    }

    // MARK: - Troca de espaço

    /// Troca de espaço. Com uma equipe, baixa as conversas dela; com `nil`,
    /// volta ao espaço Pessoal. Equipes que não estão na lista são ignoradas.
    func ativar(_ equipe: EquipeDisponivel?) async {
        geracao = UUID()
        erro = nil
        conversasDaEquipe = []
        guard let equipe else {
            espacoAtivo = nil
            carregando = false
            defaults.removeObject(forKey: Self.chaveDoEspacoAtivo)
            return
        }
        guard let atual = equipes.first(where: { $0.id == equipe.id }) else { return }
        espacoAtivo = atual
        defaults.set(atual.id, forKey: Self.chaveDoEspacoAtivo)
        await baixarConversas()
    }

    /// Rebaixa as conversas do espaço ativo (no Pessoal não faz nada).
    func atualizar() async {
        guard espacoAtivo != nil else { return }
        await baixarConversas()
    }

    // MARK: - Entrar e sair

    /// Entra numa equipe pelo código de 6 caracteres e ativa o espaço dela.
    /// Em caso de falha preenche `erro` e devolve `false`.
    func entrar(codigo: String) async -> Bool {
        erro = nil
        carregando = true
        do {
            let equipe = try await servico.entrarNaEquipe(com: codigo)
            guard EquipesDoUsuario.incluirOuAtualizar(equipe, em: defaults) else {
                await servico.abandonarZonaCompartilhada(de: equipe)
                throw ErroDeEquipeCloudKit.conviteConflitaComEquipeLocal
            }
            equipes = EquipesDoUsuario.carregar(em: defaults)
            carregando = false
            await ativar(equipes.first { $0.id == equipe.id } ?? equipe)
            // Entrou na equipe; uma falha ao baixar fica em `erro`.
            return true
        } catch {
            carregando = false
            self.erro = DiagnosticoDaSincronizacaoCloudKit.mensagem(para: error)
            return false
        }
    }

    /// Tira a equipe da lista local. Não apaga nada no iCloud nem sai do
    /// compartilhamento. Se era o espaço ativo, volta ao Pessoal.
    func sair(_ equipe: EquipeDisponivel) {
        equipes.removeAll { $0.id == equipe.id }
        EquipesDoUsuario.salvar(equipes, em: defaults)
        guard espacoAtivo?.id == equipe.id else { return }
        geracao = UUID()
        espacoAtivo = nil
        conversasDaEquipe = []
        carregando = false
        defaults.removeObject(forKey: Self.chaveDoEspacoAtivo)
    }

    // MARK: - Envio

    /// Envia (cria ou substitui) uma conversa na zona da equipe ativa, no
    /// mesmo JSON que o Mac lê. Só texto: a mídia continua local. Não é usado
    /// pela UI nesta etapa (conversas de equipe são somente leitura); a
    /// permissão de escrita é validada pelo CloudKit. Sem equipe ativa, não
    /// faz nada.
    func enviar(_ arquivo: Arquivo) async {
        guard let equipe = espacoAtivo else { return }
        do {
            try await sincronizador.enviar(arquivo, para: equipe)
            erro = nil
        } catch {
            self.erro = DiagnosticoDaSincronizacaoCloudKit.mensagem(para: error)
        }
    }

    // MARK: - Download

    private func baixarConversas() async {
        guard var equipe = espacoAtivo, equipe.zonaCloudKit != nil else {
            // Equipe só local (nunca publicada): nada a baixar.
            return
        }
        let minhaGeracao = geracao
        carregando = true
        defer { if minhaGeracao == geracao { carregando = false } }
        do {
            // Equipes aceitas por versões antigas guardavam só o nome da zona.
            let corrigida = try await servico.completarReferenciaDaZonaCompartilhada(da: equipe)
            guard minhaGeracao == geracao else { return }
            if corrigida != equipe {
                equipe = corrigida
                guardarAtualizada(corrigida)
            }
            let recebidas = try await sincronizador.baixarComVersoes(da: equipe)
            guard minhaGeracao == geracao else { return }
            conversasDaEquipe = recebidas
                .map(\.arquivo)
                .sorted { $0.entradaNaBiblioteca > $1.entradaNaBiblioteca }
            erro = nil
        } catch {
            guard minhaGeracao == geracao else { return }
            self.erro = DiagnosticoDaSincronizacaoCloudKit.mensagem(para: error)
        }
    }

    private func guardarAtualizada(_ equipe: EquipeDisponivel) {
        if let indice = equipes.firstIndex(where: { $0.id == equipe.id }) {
            equipes[indice] = equipe
        }
        EquipesDoUsuario.salvar(equipes, em: defaults)
        if espacoAtivo?.id == equipe.id { espacoAtivo = equipe }
    }
}
