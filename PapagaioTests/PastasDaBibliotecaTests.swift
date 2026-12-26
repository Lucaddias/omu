import Foundation
import PapagaioCore
import SwiftData
import Testing
@testable import Papagaio

// O ciclo de vida das pastas vivia privado na BibliotecaHomeView.

@MainActor
private func bibliotecaDeTeste() throws -> Biblioteca {
    let raiz = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: raiz, withIntermediateDirectories: true)

    let biblioteca = Biblioteca(
        armazenamento: Armazenamento(raiz: raiz),
        repositorio: SwiftDataRepository(
            modelContainer: try SwiftDataRepository.containerLocal(
                nome: UUID().uuidString, emMemoria: true
            )
        ),
        espaco: EspacoID()
    )
    biblioteca.processamentoAutomatico = false
    return biblioteca
}

// Estes testes leem e regravam as mesmas chaves globais de `UserDefaults` (pastas e lixeira de pastas). Em
// paralelo, um apagava o retrato que o outro acabara de guardar e a suíte falhava de vez em quando.
@Suite(.serialized)
struct PastasDaBibliotecaTests {
    @MainActor
    @Test("Apagar a pasta leva as conversas para a lixeira com retrato; restaurar devolve tudo")
    func pastaApagaERestauraCicloCompleto() async throws {
        let biblioteca = try bibliotecaDeTeste()
        let nome = "PastaTeste-\(UUID().uuidString.prefix(6))"

        let arquivo = try #require(
            await biblioteca.registrar(
                titulo: "Na pasta",
                pastaRelativa: Armazenamento.caminhoRelativo(id: UUID()),
                duracao: 30
            )
        )
        PreferenciasVisuaisDoArquivo.definirPasta(nome, para: arquivo.id)

        // Apagar: a conversa sai de cena junto, e o retrato fica na lixeira.
        #expect(await PastasDaBiblioteca.apagar(nome, biblioteca: biblioteca))

        #expect(biblioteca.arquivos.isEmpty)
        #expect(biblioteca.arquivosNaLixeira.map(\.id) == [arquivo.id])
        let retrato = try #require(LixeiraDePastas.itens().first { $0.nome == nome })
        #expect(retrato.conversas == [arquivo.id.rawValue])
        #expect(!PreferenciasVisuaisDoArquivo.pastas().contains(nome))

        // Restaurar: a pasta volta, e a conversa volta com o rótulo.
        await PastasDaBiblioteca.restaurar(retrato, biblioteca: biblioteca)

        #expect(biblioteca.arquivosNaLixeira.isEmpty)
        #expect(biblioteca.arquivos.map(\.id) == [arquivo.id])
        #expect(PreferenciasVisuaisDoArquivo.pasta(arquivo.id) == nome)
        #expect(!LixeiraDePastas.itens().contains { $0.nome == nome })

        // Limpeza: tira a pasta de teste das chaves globais do usuário.
        PreferenciasVisuaisDoArquivo.definirPasta(nil, para: arquivo.id)
        let restantes = PreferenciasVisuaisDoArquivo.pastas().filter { $0 != nome }
        UserDefaults.standard.set(restantes, forKey: "pastasDaBiblioteca")
    }

    @MainActor
    @Test("Restaurar só uma conversa mantém a outra na pasta apagada")
    func restaurarConversaSoltaSemRotulo() async throws {
        let biblioteca = try bibliotecaDeTeste()
        let nome = "PastaTeste-\(UUID().uuidString.prefix(6))"

        let arquivo = try #require(await biblioteca.registrar(
            titulo: "Só ela", pastaRelativa: Armazenamento.caminhoRelativo(id: UUID()), duracao: 30
        ))
        let outra = try #require(await biblioteca.registrar(
            titulo: "Fica na pasta", pastaRelativa: Armazenamento.caminhoRelativo(id: UUID()), duracao: 40
        ))
        defer {
            PreferenciasVisuaisDoArquivo.definirPasta(nil, para: arquivo.id)
            PreferenciasVisuaisDoArquivo.definirPasta(nil, para: outra.id)
            if let pasta = LixeiraDePastas.itens().first(where: { $0.nome == nome }) { LixeiraDePastas.remover(pasta) }
            UserDefaults.standard.set(
                PreferenciasVisuaisDoArquivo.pastas().filter { $0 != nome }, forKey: "pastasDaBiblioteca"
            )
            AparenciaDasPastas.esquecer(nome)
        }
        PreferenciasVisuaisDoArquivo.definirPasta(nome, para: arquivo.id)
        PreferenciasVisuaisDoArquivo.definirPasta(nome, para: outra.id)
        #expect(await PastasDaBiblioteca.apagar(nome, biblioteca: biblioteca))

        await PastasDaBiblioteca.restaurarConversa(arquivo, biblioteca: biblioteca)

        #expect(biblioteca.arquivos.map(\.id) == [arquivo.id])
        #expect(PreferenciasVisuaisDoArquivo.pasta(arquivo.id) == nil)
        #expect(biblioteca.arquivosNaLixeira.map(\.id) == [outra.id])
        let retrato = try #require(LixeiraDePastas.itens().first { $0.nome == nome })
        #expect(retrato.conversas == [outra.id.rawValue])

        #expect(await PastasDaBiblioteca.restaurar(retrato, biblioteca: biblioteca))
        #expect(PreferenciasVisuaisDoArquivo.pasta(outra.id) == nome)
        #expect(PreferenciasVisuaisDoArquivo.pasta(arquivo.id) == nil)
    }

    @MainActor
    @Test("Restaurar tudo devolve pasta, rótulos e conversas avulsas em ordem")
    func restaurarTudoMantemOsVinculosDasPastas() async throws {
        let biblioteca = try bibliotecaDeTeste()
        let nome = "PastaTeste-\(UUID().uuidString.prefix(6))"

        let naPasta = try #require(
            await biblioteca.registrar(
                titulo: "Na pasta",
                pastaRelativa: Armazenamento.caminhoRelativo(id: UUID()),
                duracao: 30
            )
        )
        let avulsa = try #require(
            await biblioteca.registrar(
                titulo: "Avulsa",
                pastaRelativa: Armazenamento.caminhoRelativo(id: UUID()),
                duracao: 30
            )
        )
        PreferenciasVisuaisDoArquivo.definirPasta(nome, para: naPasta.id)
        #expect(await PastasDaBiblioteca.apagar(nome, biblioteca: biblioteca))
        await biblioteca.moverParaLixeira(avulsa)

        await PastasDaBiblioteca.restaurarTudo(biblioteca: biblioteca)

        #expect(biblioteca.arquivosNaLixeira.isEmpty)
        #expect(Set(biblioteca.arquivos.map(\.id)) == [naPasta.id, avulsa.id])
        #expect(PreferenciasVisuaisDoArquivo.pasta(naPasta.id) == nome)
        #expect(PreferenciasVisuaisDoArquivo.pasta(avulsa.id) == nil)
        #expect(PreferenciasVisuaisDoArquivo.pastas().contains(nome))
        #expect(!LixeiraDePastas.itens().contains { $0.nome == nome })

        PreferenciasVisuaisDoArquivo.definirPasta(nil, para: naPasta.id)
        let restantes = PreferenciasVisuaisDoArquivo.pastas().filter { $0 != nome }
        UserDefaults.standard.set(restantes, forKey: "pastasDaBiblioteca")
    }

    @MainActor
    @Test("Renomear e restaurar pasta preserva ajuste e invalida capa em cache")
    func aparenciaDaPastaPreservaEstadoCompleto() throws {
        let origem = "Origem-\(UUID())"
        let destino = "Destino-\(UUID())"
        defer { AparenciaDasPastas.esquecer(origem); AparenciaDasPastas.esquecer(destino) }
        UserDefaults.standard.set("ajustar", forKey: "ajusteDaCapaDaPasta." + origem)
        AparenciaDasPastas.definirFavorita(true, para: origem)
        UserDefaults.standard.set("#278153", forKey: "corLivreDaPasta." + origem)
        UserDefaults.standard.set(Data([1, 2, 3]), forKey: "capaDaPasta." + origem)
        UserDefaults.standard.set("ajustar", forKey: "ajusteDaCapaDaPasta." + origem)
        let retrato = AparenciaDasPastas.estado(de: origem)
        let dados = try JSONEncoder().encode(retrato)
        let decodificado = try JSONDecoder().decode(AparenciaDasPastas.Estado.self, from: dados)
        #expect(decodificado.corLivre == "#278153")
        #expect(decodificado.capa == Data([1, 2, 3]))
        #expect(decodificado.ajuste == "ajustar")

        AparenciaDasPastas.renomear(de: origem, para: destino)
        #expect(AparenciaDasPastas.estado(de: destino) == retrato)
        #expect(UserDefaults.standard.object(forKey: "ajusteDaCapaDaPasta." + origem) == nil)
        AparenciaDasPastas.esquecer(destino)
        AparenciaDasPastas.restaurar(decodificado, para: destino)
        #expect(AparenciaDasPastas.estado(de: destino) == retrato)

        let legado = try JSONDecoder().decode(AparenciaDasPastas.Estado.self, from: Data(#"{"favorita":false}"#.utf8))
        AparenciaDasPastas.restaurar(legado, para: destino)
        #expect(!AparenciaDasPastas.favorita(destino))
        #expect(UserDefaults.standard.object(forKey: "ajusteDaCapaDaPasta." + destino) == nil)
    }

    @MainActor
    @Test("Apagar pasta num espaço não remove rótulos nem a pasta global usada em outro espaço")
    func apagarPastaPreservaOutroEspaco() async throws {
        let biblioteca = try bibliotecaDeTeste()
        let espacoA = biblioteca.espaco
        let espacoB = EspacoID()
        let nome = "Compartilhada-\(UUID().uuidString.prefix(6))"
        let arquivoA = try #require(await biblioteca.registrar(
            titulo: "Em A", pastaRelativa: Armazenamento.caminhoRelativo(id: UUID()), duracao: 10
        ))
        await biblioteca.usarEspaco(espacoB)
        let arquivoB = try #require(await biblioteca.registrar(
            titulo: "Em B", pastaRelativa: Armazenamento.caminhoRelativo(id: UUID()), duracao: 10
        ))
        defer {
            PreferenciasVisuaisDoArquivo.definirPasta(nil, para: arquivoA.id)
            PreferenciasVisuaisDoArquivo.definirPasta(nil, para: arquivoB.id)
            for item in LixeiraDePastas.itens() where item.nome == nome { LixeiraDePastas.remover(item) }
            UserDefaults.standard.set(
                PreferenciasVisuaisDoArquivo.pastas().filter { $0 != nome }, forKey: "pastasDaBiblioteca"
            )
            AparenciaDasPastas.esquecer(nome)
        }
        PreferenciasVisuaisDoArquivo.definirPasta(nome, para: arquivoA.id)
        PreferenciasVisuaisDoArquivo.definirPasta(nome, para: arquivoB.id)

        await biblioteca.usarEspaco(espacoA)
        #expect(await PastasDaBiblioteca.apagar(nome, biblioteca: biblioteca))

        #expect(PreferenciasVisuaisDoArquivo.pasta(arquivoA.id) == nil)
        #expect(PreferenciasVisuaisDoArquivo.pasta(arquivoB.id) == nome)
        #expect(PreferenciasVisuaisDoArquivo.pastas().contains(nome))
        let loja = LojaDoMac(
            biblioteca: biblioteca, gravador: GravadorViewModel(armazenamento: biblioteca.armazenamento), avisos: Avisos()
        )
        loja.atualizarApagadas()
        #expect(loja.apagadas == 2) // conversa A + retrato da pasta em A

        await biblioteca.usarEspaco(espacoB)
        loja.atualizarApagadas()
        #expect(loja.apagadas == 0)
        #expect(await PastasDaBiblioteca.apagar(nome, biblioteca: biblioteca))
        #expect(!PreferenciasVisuaisDoArquivo.pastas().contains(nome))
    }

    @MainActor
    @Test("Voltar cor da pasta para padrão remove também a chave legada corDaPasta")
    func resetarCorRemoveChaveLegada() {
        let pasta = "CorLegada-\(UUID().uuidString.prefix(6))"
        defer { AparenciaDasPastas.esquecer(pasta) }
        UserDefaults.standard.set("azul", forKey: "corDaPasta." + pasta)
        AparenciaDasPastas.definirCorLivre(.red, para: pasta)
        #expect(AparenciaDasPastas.cor(de: pasta) == .azul)

        AparenciaDasPastas.definirCorLivre(nil, para: pasta)
        #expect(UserDefaults.standard.object(forKey: "corDaPasta." + pasta) == nil)
        #expect(UserDefaults.standard.object(forKey: "corLivreDaPasta." + pasta) == nil)
        #expect(AparenciaDasPastas.cor(de: pasta) == .padrao)
    }
}
