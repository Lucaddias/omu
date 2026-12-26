import Foundation
import Testing
import UniformTypeIdentifiers
@testable import Papagaio

@MainActor
struct MidiaSoltaTests {
    @Test("Uma imagem sem arquivo vira um arquivo com extensão e nome legível")
    func imagemDoNavegador() async throws {
        let dados = Data([0x89, 0x50, 0x4E, 0x47])
        let provedor = NSItemProvider(item: dados as NSData, typeIdentifier: UTType.png.identifier)
        provedor.suggestedName = "Planta: térreo/1"
        let url = try #require(await MidiaSolta.arquivo(de: provedor))
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        #expect(url.lastPathComponent == "Planta. térreo-1.png")
        #expect(try Data(contentsOf: url) == dados)
    }

    @Test("O que vem do Finder é o próprio arquivo, sem cópia")
    func arquivoDoFinder() async throws {
        let original = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).txt")
        try Data("oi".utf8).write(to: original)
        defer { try? FileManager.default.removeItem(at: original) }
        let provedor = try #require(NSItemProvider(contentsOf: original))
        provedor.registerObject(original as NSURL, visibility: .all)
        #expect(await MidiaSolta.arquivo(de: provedor)?.standardizedFileURL == original.standardizedFileURL)
    }

    @Test("Sem nome sugerido, o tipo e a data dizem o que é")
    func semNome() {
        let nome = MidiaSolta.nome(sugerido: nil, tipo: .jpeg, agora: Date(timeIntervalSince1970: 0))
        #expect(nome.hasPrefix("Imagem "))
        #expect(nome.hasSuffix(".jpeg") || nome.hasSuffix(".jpg"))
        #expect(!nome.contains("/") && !nome.contains(":"))
        #expect(MidiaSolta.nome(sugerido: "ata.pdf", tipo: .pdf) == "ata.pdf")
    }
}
