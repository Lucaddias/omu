import Foundation
import Observation
import PapagaioCore

/// A ficha aberta para preencher: quem participou, a descrição, a data. Nada muda na conversa até guardar.
@MainActor
@Observable
final class FichaDaConversa: Identifiable {
    let conversa: Arquivo
    /// Acabou de ser gravada: a ficha apareceu sozinha, ninguém pediu para editar.
    let nova: Bool

    var titulo: String
    var entrevistado: String
    var emailDoEntrevistado: String
    var entrevistadores: String
    var emailDosEntrevistadores: String
    var descricao: String
    var formato: String
    var data: Date

    init(_ conversa: Arquivo, nova: Bool) {
        self.conversa = conversa
        self.nova = nova
        let guardada = PreferenciasVisuaisDoArquivo.metadados(conversa.id)
        titulo = conversa.resumo?.titulo ?? conversa.titulo
        entrevistado = guardada.entrevistado
        emailDoEntrevistado = guardada.emailDoEntrevistado
        entrevistadores = guardada.entrevistadores
        emailDosEntrevistadores = guardada.emailDosEntrevistadores
        descricao = guardada.descricao
        formato = guardada.formato
        data = conversa.criadoEm
    }

    var participantes: Int { nomesDePessoas(entrevistado).count + nomesDePessoas(entrevistadores).count }

    /// Guarda o que é da ficha e devolve o título para a biblioteca. `nil`: sem título não há o que guardar.
    func guardarMetadados() -> String? {
        func limpo(_ texto: String) -> String { texto.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard !limpo(titulo).isEmpty else { return nil }
        let novos = MetadadosVisuaisDoArquivo(
            entrevistado: limpo(entrevistado), emailDoEntrevistado: limpo(emailDoEntrevistado),
            entrevistadores: limpo(entrevistadores), emailDosEntrevistadores: limpo(emailDosEntrevistadores),
            descricao: limpo(descricao), formato: limpo(formato), participantes: max(1, participantes)
        )
        // Antes de sobrescrever: a foto de cada pessoa é guardada pelo nome, e corrigir um nome a deixaria
        // numa chave que nada mais lê.
        let antigos = PreferenciasVisuaisDoArquivo.metadados(conversa.id)
        FotosDePessoas.migrarAoEditarNomes(de: antigos.entrevistado, para: novos.entrevistado)
        FotosDePessoas.migrarAoEditarNomes(de: antigos.entrevistadores, para: novos.entrevistadores)
        PreferenciasVisuaisDoArquivo.definirMetadados(novos, para: conversa.id)
        return limpo(titulo)
    }
}
