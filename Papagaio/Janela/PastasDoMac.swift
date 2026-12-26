import Observation
import PapagaioCore
import SwiftUI

/// As pastas, as favoritas e as fichas para a interface. Elas moram no `UserDefaults`, que não avisa ninguém: toda mudança passa por aqui
/// para a barra e a lista se redesenharem.
@MainActor
@Observable
final class PastasDoMac {
    private struct ChaveDeContagem: Equatable {
        let geracaoDasPastas: Int
        let geracaoDaLista: Int
        let geracaoDeCarga: Int
    }

    private struct ResumoDeContagens {
        let porPasta: [String: Int]
        let favoritas: Int
    }

    @ObservationIgnored private let biblioteca: Biblioteca
    @ObservationIgnored private let avisos: Avisos
    @ObservationIgnored private var cacheDeContagem: (chave: ChaveDeContagem, valor: ResumoDeContagens)?
    @ObservationIgnored private(set) var recalculosDeContagem = 0
    private var geracao = 0

    init(biblioteca: Biblioteca, avisos: Avisos) {
        self.biblioteca = biblioteca
        self.avisos = avisos
    }

    private func ler<Valor>(_ leitura: () -> Valor) -> Valor {
        _ = geracao
        return leitura()
    }

    func reler() { geracao += 1 }

    /// As favoritas primeiro.
    var nomes: [String] {
        let todas = ler(PreferenciasVisuaisDoArquivo.pastas)
        return todas.filter(pastaFavorita) + todas.filter { !pastaFavorita($0) }
    }

    func pasta(de id: ArquivoID) -> String? { ler { PreferenciasVisuaisDoArquivo.pasta(id) } }
    func favorita(_ id: ArquivoID) -> Bool { ler { PreferenciasVisuaisDoArquivo.favorito(id) } }
    func ficha(de id: ArquivoID) -> MetadadosVisuaisDoArquivo { ler { PreferenciasVisuaisDoArquivo.metadados(id) } }
    func cor(de pasta: String) -> Color { ler { AparenciaDasPastas.corResolvida(de: pasta) } }

    /// Em Conversas estão todas; numa pasta ou nas favoritas, só as dela.
    func pertence(_ id: ArquivoID, a lugar: NavegacaoDoMac.Lugar) -> Bool {
        switch lugar {
        case .favoritas: favorita(id)
        case let .pasta(nome): pasta(de: id) == nome
        default: true
        }
    }

    private func contagensAtuais() -> ResumoDeContagens {
        _ = geracao
        let arquivos = biblioteca.arquivos
        let chave = ChaveDeContagem(
            geracaoDasPastas: geracao,
            geracaoDaLista: biblioteca.geracaoDaLista,
            geracaoDeCarga: biblioteca.geracaoDeCarga
        )
        if let cacheDeContagem, cacheDeContagem.chave == chave {
            return cacheDeContagem.valor
        }
        var porPasta: [String: Int] = [:]
        var favoritas = 0
        for arquivo in arquivos {
            if let pasta = PreferenciasVisuaisDoArquivo.pasta(arquivo.id) {
                porPasta[pasta, default: 0] += 1
            }
            if PreferenciasVisuaisDoArquivo.favorito(arquivo.id) {
                favoritas += 1
            }
        }
        let resumo = ResumoDeContagens(porPasta: porPasta, favoritas: favoritas)
        cacheDeContagem = (chave, resumo)
        recalculosDeContagem += 1
        return resumo
    }

    var quantidadeDeFavoritas: Int {
        contagensAtuais().favoritas
    }

    func quantidade(em pasta: String) -> Int {
        contagensAtuais().porPasta[pasta, default: 0]
    }

    @discardableResult
    func criar(_ nome: String) -> Bool {
        let limpo = nome.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !limpo.isEmpty else { return false }
        PreferenciasVisuaisDoArquivo.criarPasta(limpo)
        reler()
        return true
    }

    func renomear(_ antigo: String, para novo: String) -> Bool {
        let limpo = novo.trimmingCharacters(in: .whitespacesAndNewlines)
        PreferenciasVisuaisDoArquivo.renomearPasta(antigo, para: limpo)
        reler()
        return nomes.contains(limpo)
    }

    func pastaFavorita(_ pasta: String) -> Bool { ler { AparenciaDasPastas.favorita(pasta) } }

    func favoritarPasta(_ pasta: String, _ favorita: Bool) {
        AparenciaDasPastas.definirFavorita(favorita, para: pasta)
        reler()
    }

    /// `nil`: volta à cor do app.
    func pintar(_ pasta: String, de cor: Color?) {
        AparenciaDasPastas.definirSemCor(false, para: pasta)
        AparenciaDasPastas.definirCorLivre(cor, para: pasta)
        reler()
    }

    func tirarCor(da pasta: String) {
        AparenciaDasPastas.definirSemCor(true, para: pasta)
        reler()
    }

    func apagar(_ pasta: String) {
        Task {
            await PastasDaBiblioteca.apagar(pasta, biblioteca: biblioteca)
            reler()
            avisos.mostrar(
                "Pasta “%@” apagada".localized(pasta), simbolo: "trash.fill",
                acao: .init(titulo: "Desfazer".localized) { [self] in
                    guard let guardada = LixeiraDePastas.itens(no: biblioteca.espaco).first(where: { $0.nome == pasta }) else { return }
                    Task {
                        await PastasDaBiblioteca.restaurar(guardada, biblioteca: biblioteca)
                        reler()
                    }
                }
            )
        }
    }

    func mover(_ ids: [ArquivoID], para pasta: String?) {
        guard !ids.isEmpty else { return }
        let antes = ids.map { ($0, PreferenciasVisuaisDoArquivo.pasta($0)) }
        guard antes.contains(where: { $0.1 != pasta }) else { return }
        for id in ids { PreferenciasVisuaisDoArquivo.definirPasta(pasta, para: id) }
        reler()
        avisos.mostrar(
            pasta.map { "Movida para %@".localized($0) } ?? "Tirada da pasta".localized, simbolo: "folder.fill",
            acao: .init(titulo: "Desfazer".localized) { [self] in
                for (id, anterior) in antes { PreferenciasVisuaisDoArquivo.definirPasta(anterior, para: id) }
                reler()
            }
        )
    }

    func favoritar(_ ids: [ArquivoID], _ favorita: Bool) {
        for id in ids { PreferenciasVisuaisDoArquivo.definirFavorito(favorita, para: id) }
        reler()
    }
}

/// Uma conversa arrastada da lista para uma pasta.
struct ConversaArrastada: Codable, Transferable {
    let id: ArquivoID

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .init(exportedAs: "com.papagaio.conversa"))
    }
}
