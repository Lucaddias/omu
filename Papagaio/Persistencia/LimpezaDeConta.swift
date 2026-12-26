import Foundation
import PapagaioCore

/// Remove todo estado auxiliar de uma conversa depois que SwiftData e a pasta de gravação já foram
/// excluídos com sucesso.
@MainActor
enum LimpezaDeArquivo {
    static func executar(_ id: ArquivoID, em defaults: UserDefaults = .standard) {
        TarefasDaConversa.remover(id, em: defaults)
        MidiasDaConversa.remover(id, em: defaults)
        PreferenciasVisuaisDoArquivo.remover(id, em: defaults)
        // Preferências de cartões antigos só saem quando a conversa é excluída de vez.
        let sufixo = id.rawValue.uuidString
        for prefixo in ["corDaFaixaDoCartao.", "bannerDoCartao.", "ajusteDoBannerDoCartao.", "faixaSemCorDoCartao."] {
            defaults.removeObject(forKey: prefixo + sufixo)
        }
        LixeiraDeMidia.removerRegistros(do: id, em: defaults)
        LixeiraDeTarefas.removerRegistros(do: id, em: defaults)
        LixeiraDePastas.removerReferencias(ao: id, em: defaults)
        FalantePreservadoParaTrecho.limpar(id, em: defaults)
    }
}

/// Apaga dados auxiliares por ID do espaço pessoal para preservar equipes. Preferências globais, pastas
/// compartilhadas, fotos e modelos seguem disponíveis nos demais espaços.
@MainActor
enum LimpezaDeConta {
    static func executar(
        arquivos: some Sequence<ArquivoID>,
        em defaults: UserDefaults = .standard
    ) {
        for arquivoID in Set(arquivos) {
            LimpezaDeArquivo.executar(arquivoID, em: defaults)
        }

        // O espaço individual renasce na próxima abertura da biblioteca.
        defaults.removeObject(forKey: "espacoIndividual")
        EstadoDasReunioesCalendar(defaults: defaults).removerTodos()
    }
}

/// Cofre mínimo necessário para a exclusão local das integrações. A operação não chama endpoints
/// remotos: seu contrato é impedir que um perfil criado depois herde tokens do Google Calendar ou do
/// Granola.
protocol CofreDeCredenciaisDaConta: Sendable {
    func apagar(conta: String)
}

extension CofreDeTokens: CofreDeCredenciaisDaConta {}

enum LimpezaDeCredenciaisDaConta {
    static func executar(
        google: any CofreDeCredenciaisDaConta = CofreDeTokens(servico: "papagaio:google-calendar"),
        granola: any CofreDeCredenciaisDaConta = CofreDeTokens(servico: "papagaio:granola")
    ) {
        for conta in ["access_token", "access_token_expires", "refresh_token", "pkce"] {
            google.apagar(conta: conta)
        }
        for conta in ["access_token", "access_token_expires", "refresh_token", "client", "pkce"] {
            granola.apagar(conta: conta)
        }
    }
}
