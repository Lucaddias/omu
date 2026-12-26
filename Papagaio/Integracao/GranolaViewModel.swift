import Foundation
import Observation
import os
import PapagaioCore

/// Estado da conexão com a conta do Granola.
enum EstadoDaConexaoGranola: Equatable {
    case desconectado
    case conectando
    case conectado(ContaExterna)
    case falhou(String)

    var conectado: Bool {
        if case .conectado = self { return true }
        return false
    }
}

/// A conexão Granola da interface: OAuth no navegador (DCR + PKCE), a conta conectada e a importação de
/// reuniões para a biblioteca local. Só este view model conhece `SessaoOAuth`/`FonteGranola`; as telas
/// recebem estados e listas prontos.
@MainActor
@Observable
final class GranolaViewModel {
    private(set) var estado: EstadoDaConexaoGranola = .desconectado
    private(set) var reunioes: [ReuniaoExterna] = []
    private(set) var carregandoReunioes = false
    private(set) var importando = false
    /// Falha da última importação (recuperável: as outras reuniões seguem).
    private(set) var falhaDeImportacao: String?

    var aoNotificar: (@MainActor (_ titulo: String, _ mensagem: String, _ tipo: NotificacaoDoApp.Tipo) -> Void)?

    private let servidorMCP: URL
    private let cofre = CofreDeTokens(servico: "papagaio:granola")
    private var sessao: SessaoOAuth?
    private var fonte: FonteGranola?
    private let registro = Logger(subsystem: "Papagaio", category: "Granola")
    private var tarefaDeConexao: Task<Void, Never>?
    private var idDaTarefaDeConexao: UUID?
    private var tarefaDeImportacao: Task<Int, Never>?
    private var idDaTarefaDeImportacao: UUID?

    init(servidorMCP: URL = URL(string: "https://mcp.granola.ai/mcp")!) {
        self.servidorMCP = servidorMCP
    }

    // MARK: - Conexão

    func conectar() async {
        guard tarefaDeConexao == nil, !estado.conectado, !(estado == .conectando) else { return }
        let id = UUID()
        let tarefa = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.executarConexao()
        }
        idDaTarefaDeConexao = id
        tarefaDeConexao = tarefa
        await tarefa.value
        if idDaTarefaDeConexao == id {
            tarefaDeConexao = nil
            idDaTarefaDeConexao = nil
        }
    }

    private func executarConexao() async {
        estado = .conectando
        registro.info("Iniciando conexão com o Granola")

        let sessao = SessaoOAuth(
            servidorMCP: servidorMCP,
            cofre: cofre,
            apresentador: ApresentadorDeSessaoDeAutorizacao()
        )
        self.sessao = sessao

        do {
            let cliente = ClienteMCP(url: servidorMCP) { forcar in
                try await sessao.tokenDeAcesso(forcandoRenovacao: forcar)
            }
            let fonte = FonteGranola(cliente: cliente)
            let conta = try await fonte.conta()
            self.fonte = fonte
            estado = .conectado(conta)
            // Sem o e-mail: no log unificado ele ficaria legível no Console e em qualquer sysdiagnose
            // enviado a terceiros.
            registro.info("Conta do Granola conectada")
            await carregarReunioes()
        } catch {
            self.sessao = nil
            self.fonte = nil
            estado = .falhou(ErroDaConexao.descricao(do: error))
            registro.error("Conexão falhou: \(ErroDaConexao.descricao(do: error), privacy: .public)")
        }
    }

    func desconectar() async {
        await sessao?.sair()
        sessao = nil
        fonte = nil
        reunioes = []
        falhaDeImportacao = nil
        estado = .desconectado
    }

    /// Descarta a sessão e os resultados em memória sem exigir uma chamada de
    /// revogação. A limpeza do Keychain é feita pela cascata da conta.
    func encerrarLocalmenteParaExclusaoDoPerfil() async {
        let conexao = tarefaDeConexao
        let importacao = tarefaDeImportacao
        conexao?.cancel()
        importacao?.cancel()
        if let conexao { await conexao.value }
        if let importacao { _ = await importacao.value }

        tarefaDeConexao = nil
        idDaTarefaDeConexao = nil
        tarefaDeImportacao = nil
        idDaTarefaDeImportacao = nil
        sessao = nil
        fonte = nil
        reunioes = []
        carregandoReunioes = false
        importando = false
        falhaDeImportacao = nil
        estado = .desconectado
    }

    /// Reune a lista da conta. Usado pela UI também para "atualizar".
    func recarregar() async {
        guard estado.conectado else { return }
        await carregarReunioes()
    }

    #if DEBUG
    func simular(estado: EstadoDaConexaoGranola, reunioes: [ReuniaoExterna] = [], falha: String? = nil) {
        self.estado = estado
        self.reunioes = reunioes
        falhaDeImportacao = falha
    }
    #endif

    private func carregarReunioes() async {
        guard let fonte else { return }
        carregandoReunioes = true
        defer { carregandoReunioes = false }
        do {
            reunioes = try await fonte.listarReunioes()
            registro.info("\(self.reunioes.count) reuniões carregadas da conta")
        } catch {
            falhaDeImportacao = ErroDaConexao.descricao(do: error)
            registro.error("Falha ao carregar reuniões: \(ErroDaConexao.descricao(do: error), privacy: .public)")
        }
    }

    // MARK: - Importação

    /// Importa as reuniões selecionadas para a biblioteca local. A transcrição é pedida quando existe
    /// (planos pagos); Basic e falhas de transcrição entram com notas e resumo.
    func importar(_ ids: Set<String>, biblioteca: Biblioteca) async -> Int {
        guard tarefaDeImportacao == nil else { return 0 }
        let id = UUID()
        let tarefa = Task { @MainActor [weak self, weak biblioteca] () -> Int in
            guard let self, let biblioteca else { return 0 }
            return await self.executarImportacao(ids, biblioteca: biblioteca)
        }
        idDaTarefaDeImportacao = id
        tarefaDeImportacao = tarefa
        let quantidade = await tarefa.value
        if idDaTarefaDeImportacao == id {
            tarefaDeImportacao = nil
            idDaTarefaDeImportacao = nil
        }
        return quantidade
    }

    /// Usa a mesma chave de registrarExterna antes de pedir notas ou transcrições.
    /// A biblioteca ainda valida novamente ao salvar, depois da espera pela rede.
    static func pendentes(
        _ reunioes: [ReuniaoExterna], ids: Set<String>, identificador: String, existentes: Set<String>
    ) -> [ReuniaoExterna] {
        var vistos = existentes
        return reunioes.filter { ids.contains($0.id) && vistos.insert("\(identificador):\($0.id)").inserted }
    }

    private func executarImportacao(_ ids: Set<String>, biblioteca: Biblioteca) async -> Int {
        guard let fonte, estado.conectado, !importando else { return 0 }
        importando = true
        falhaDeImportacao = nil
        defer { importando = false }
        registro.info("Importando \(ids.count) reunião(ns)")

        var salvas = 0
        let existentes = Set((biblioteca.arquivos + biblioteca.arquivosNaLixeira).compactMap(\.idExterno))
        let selecionadas = Self.pendentes(
            reunioes, ids: ids, identificador: fonte.identificador, existentes: existentes
        )
        guard !selecionadas.isEmpty else {
            if reunioes.contains(where: { ids.contains($0.id) }) {
                aoNotificar?("Reuniões já importadas".localized,
                             "As reuniões selecionadas já estão na biblioteca ou na lixeira.".localized, .sucesso)
            }
            return 0
        }
        do {
            try await fonte.importar(ids: selecionadas.map(\.id)) { id, resultado in
                switch resultado {
                case let .success(detalhe):
                    if await biblioteca.registrarExterna(detalhe, identificador: fonte.identificador) != nil {
                        salvas += 1
                    }
                case let .failure(erro):
                    let titulo = selecionadas.first { $0.id == id }?.titulo ?? "Reunião".localized
                    falhaDeImportacao = "\(titulo): \(ErroDaConexao.descricao(do: erro))"
                }
            }
        } catch is CancellationError {
            return salvas
        } catch {
            falhaDeImportacao = ErroDaConexao.descricao(do: error)
        }
        if salvas > 0 {
            registro.info("\(salvas) reunião(ns) importada(s)")
            aoNotificar?(
                "Reuniões importadas".localized,
                salvas == 1
                    ? "1 reunião do Granola na biblioteca.".localized
                    : "%d reuniões do Granola na biblioteca.".localized(salvas),
                .sucesso
            )
        }
        return salvas
    }

    // MARK: - Apoio

    private enum ErroDaConexao {
        static func descricao(do erro: any Error) -> String {
            if let localizado = erro as? any LocalizedError,
               let mensagem = localizado.errorDescription {
                return mensagem
            }
            return erro.localizedDescription
        }
    }
}

/// Fala do Granola para os rótulos do contrato: `me`/`them` viram os valores canônicos; nomes próprios e
/// rótulos de diarização passam como vieram (a exceção deliberada do binário "eu"/"interlocutor",
/// porque a fonte entrega quem falou).
enum FalanteExterno {
    static func rotulo(de falante: String?) -> String? {
        switch falante {
        case "me": Speaker.eu
        case "them": Speaker.interlocutor
        default: falante
        }
    }
}
