import PapagaioCore
import SwiftUI
import Testing
@testable import OmuIOS

/// A tela da conversa em cada estado. Só rodam quando há onde guardar as
/// imagens (`OMU_RETRATOS`).
@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["OMU_RETRATOS"] != nil))
struct RetratosDoDetalhe {
    /// O app inteiro com a conversa aberta: a barra faz parte do retrato.
    private func aberta(_ loja: OmuIOSStore, _ id: ArquivoID, foco: FocoNaConversa? = nil) -> some View {
        let navegador = NavegadorIOS()
        navegador.caminhoDasConversas = [.conversa(id, foco: foco)]
        return OmuIOSRootView(store: loja, navegador: navegador).environment(navegador)
    }

    private func foto(
        _ nome: String, _ loja: OmuIOSStore, _ id: ArquivoID, foco: FocoNaConversa? = nil,
        em aparelho: Retrato.Aparelho = .iPhone, escuro: Bool = false, texto: DynamicTypeSize = .large,
        espera: Duration = .milliseconds(1_100)
    ) async throws {
        try await Retrato.tirar("detalhe-\(nome)", em: aparelho, escuro: escuro, texto: texto, espera: espera) {
            aberta(loja, id, foco: foco)
        }
    }

    private func conversa(_ titulo: String, em loja: OmuIOSStore) throws -> ArquivoID {
        try #require(loja.biblioteca.cartoes.first { $0.titulo.hasPrefix(titulo) }).id
    }

    @Test func secoes() async throws {
        let loja = await LojaDeTeste.aberta()
        let id = try conversa("Fechamento do lançamento", em: loja)
        for (nome, secao) in [("resumo", SecaoDoDetalhe.resumo), ("transcricao", .transcricao), ("notas", .notas)] {
            let foco = FocoNaConversa(secao: secao)
            try await foto(nome, loja, id, foco: foco)
            try await foto("\(nome)-escuro", loja, id, foco: foco, escuro: true)
            try await foto("\(nome)-pequeno", loja, id, foco: foco, em: .iPhonePequeno)
            try await foto("\(nome)-ax3", loja, id, foco: foco, texto: .accessibility3)
            try await foto("\(nome)-deitado", loja, id, foco: foco, em: .iPhoneDeitado)
            try await foto("\(nome)-ipad", loja, id, foco: foco, em: .iPad)
        }
    }

    @Test func busca() async throws {
        let loja = await LojaDeTeste.aberta()
        let achado = try #require(try await loja.buscar("texto").first)
        let foco = try #require(FocoNaConversa(achado, termo: "texto"))
        try await foto("busca", loja, achado.id, foco: foco)
        try await foto("busca-escuro", loja, achado.id, foco: foco, escuro: true)
        try await foto("busca-pequeno", loja, achado.id, foco: foco, em: .iPhonePequeno)
        try await foto("busca-ax3", loja, achado.id, foco: foco, texto: .accessibility3)
        try await foto("busca-deitado", loja, achado.id, foco: foco, em: .iPhoneDeitado)
        try await foto("busca-resumo", loja, achado.id, foco: FocoNaConversa(secao: .resumo, termo: "loja"))
        try await foto("busca-nada", loja, achado.id, foco: FocoNaConversa(secao: .notas, termo: "girafa"))
    }

    @Test func situacoes() async throws {
        let loja = await LojaDeTeste.aberta()
        let semResumo = try conversa("Gravação de 14:20", em: loja)
        try await foto("sem-resumo", loja, semResumo, foco: FocoNaConversa(secao: .resumo))
        try await foto("sem-resumo-escuro", loja, semResumo, foco: FocoNaConversa(secao: .resumo), escuro: true)
        try await foto("sem-notas", loja, semResumo, foco: FocoNaConversa(secao: .notas))
        // O áudio desta é longo demais para a semente gravar: está fora daqui.
        try await foto("fora-daqui", loja, try conversa("Aula de Compiladores", em: loja))
        try await foto("sem-audio", loja, try conversa("Orientação do TCC", em: loja))
        try await foto("sem-audio-notas", loja, try conversa("Aula de Compiladores", em: loja), foco: .init(secao: .notas))
        try await foto("uma-voz", loja, try conversa("Áudio do WhatsApp", em: loja))
        let esperando = try conversa("Gravação de 08:12", em: loja)
        try await foto("transcrevendo", loja, esperando, foco: FocoNaConversa(secao: .transcricao), espera: .milliseconds(500))
    }

    @Test func quemEQuem() async throws {
        let loja = await LojaDeTeste.aberta()
        let id = try conversa("Fechamento do lançamento", em: loja)
        let modelo = ModeloDoDetalhe(store: loja, conversa: id)
        await modelo.carregar()
        modelo.vozes.renomear("S2", para: "Marina")
        try await Retrato.tirar("detalhe-quem-e-quem") { QuemEQuemIOS(modelo: modelo) }
        try await Retrato.tirar("detalhe-quem-e-quem-escuro", escuro: true) { QuemEQuemIOS(modelo: modelo) }
        try await foto("transcricao-com-nomes", loja, id, foco: FocoNaConversa(secao: .transcricao))
        modelo.sair()
    }
}
