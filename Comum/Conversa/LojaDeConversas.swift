import Foundation
import PapagaioCore
import SwiftUI

/// Quem pode estar tocando áudio. Gravar cala.
@MainActor
protocol FazSom: AnyObject {
    func calar()
}

/// O que a tela de uma conversa pede a quem guarda as conversas. No iPhone é a `OmuIOSStore`; no Mac, um
/// adaptador da `Biblioteca`.
@MainActor
protocol LojaDeConversas: AnyObject {
    var defaults: UserDefaults { get }
    var fonteDeSom: (any FazSom)? { get set }
    var gravando: Bool { get }

    func cartao(_ id: ArquivoID) -> CartaoDaConversa?
    func podeEditar(_ id: ArquivoID) -> Bool
    func situacao(de cartao: CartaoDaConversa) -> SituacaoDaConversa
    func andamento(de id: ArquivoID) -> AndamentoEstimado?
    func abrirConversa(_ id: ArquivoID) async throws -> Arquivo?
    func participantesDaFicha(_ id: ArquivoID) -> [String]
    /// O áudio devia estar aqui e não está, ou não abre.
    func porqueSemAudio(_ id: ArquivoID) -> String

    func fontesDeAudio(_ arquivo: Arquivo) -> [URL]
    /// Há um iCloud ligado de onde o áudio possa vir.
    var podeBaixarAudio: Bool { get }
    func podeBaixarAudio(de id: ArquivoID) -> Bool
    func baixarAudio(de arquivo: Arquivo) async

    /// Grava só o que mudou e devolve as notas como ficaram; `nil` se não deu.
    func mudarNotas(
        de id: ArquivoID, gravando: [NotaDaConversa], apagando: Set<UUID>
    ) async -> [NotaDaConversa]?
    /// Relê uma conversa que mudou no banco por fora da tela aberta.
    func reler(_ id: ArquivoID) async

    /// Dá para corrigir o que foi transcrito errado.
    var podeCorrigir: Bool { get }
    func guardar(_ trechos: [Trecho], de id: ArquivoID) async -> Bool

    var ofertaDeResumo: OfertaDeResumo { get }
    func resumir(_ id: ArquivoID)

    func avisar(_ texto: String, simbolo: String, desfazer: (@MainActor () -> Void)?)
}

extension LojaDeConversas {
    func andamento(de id: ArquivoID) -> AndamentoEstimado? { nil }
    func participantesDaFicha(_ id: ArquivoID) -> [String] { [] }
    func porqueSemAudio(_ id: ArquivoID) -> String { "" }
    func podeBaixarAudio(de id: ArquivoID) -> Bool { podeBaixarAudio }
    var podeCorrigir: Bool { false }
    func guardar(_ trechos: [Trecho], de id: ArquivoID) async -> Bool { false }
}

/// O que dizer a quem ainda não tem resumo: para onde vai o texto e se dá para pedir agora.
struct OfertaDeResumo {
    struct Aviso {
        let texto: String
        let simbolo: String
    }

    let explicacao: String
    /// Não dá para resumir agora.
    var impedimento: Aviso?
    /// Dá, mas a pessoa precisa saber de algo.
    var ressalva: Aviso?
}

extension EnvironmentValues {
    /// Faz o que o botão de uma situação promete ("Tentar de novo", "Baixar modelo"). Quem sabe abrir ajustes
    /// é a janela, não a conversa.
    @Entry var agirNaConversa: @MainActor (SituacaoDaConversa.Acao, ArquivoID) -> Void = { _, _ in }
}
