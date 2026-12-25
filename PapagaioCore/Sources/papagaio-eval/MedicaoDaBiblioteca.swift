import Darwin
import Foundation
import PapagaioCore
import SwiftData

/// Custo de carregar a lista e de buscar numa biblioteca grande, antes e depois dos cartões. Cada medida roda
/// num processo novo, com o banco em arquivo: no mesmo processo, uma aqueceria o cache da outra.
enum MedicaoDaBiblioteca {
    private struct Medida: Codable {
        var itens = 0
        var primeira = 0.0
        var mediana = 0.0
        var picoMB = 0.0
        var retidoMB = 0.0
    }

    private enum Caso: String, CaseIterable {
        case listaAntes = "listarParaBiblioteca"
        case lista = "listarCartoes"
        case buscaComumAntes = "buscar, termo comum"
        case buscaComum = "buscarCartoes, termo comum"
        case buscaRaraAntes = "buscar, uma fala só"
        case buscaRara = "buscarCartoes, uma fala só"
        case buscaVaziaAntes = "buscar, nada achado"
        case buscaVazia = "buscarCartoes, nada achado"
        case buscaLetraAntes = "buscar, letra \"a\""
        case buscaLetra = "buscarCartoes, letra \"a\""
    }

    private static let espaco = EspacoID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!)

    static func rodar(_ argumentos: [String]) async throws {
        func valor(_ nome: String) -> String? {
            argumentos.firstIndex(of: nome).flatMap { $0 + 1 < argumentos.count ? argumentos[$0 + 1] : nil }
        }
        if let caso = valor("--caso").flatMap(Caso.init(rawValue:)), let banco = valor("--banco") {
            let medida = try await medir(caso, banco: URL(fileURLWithPath: banco), vezes: 5)
            print(String(decoding: try JSONEncoder().encode(medida), as: UTF8.self))
            return
        }

        let conversas = valor("--conversas").flatMap(Int.init) ?? 300
        let falas = valor("--falas").flatMap(Int.init) ?? 120
        let pasta = URL.temporaryDirectory.appendingPathComponent("omu-biblioteca-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: pasta) }
        let banco = pasta.appendingPathComponent("biblioteca.store")
        try await semear(banco, conversas: conversas, falas: falas)

        print("\(conversas) conversas de \(falas) falas · \(HostInfo.descricao)\n")
        print("| caso | itens | 1ª vez | mediana | pico de memória | retido |")
        print("|---|---:|---:|---:|---:|---:|")
        for caso in Caso.allCases {
            let m = try medirEmOutroProcesso(caso, banco: banco)
            print(String(
                format: "| %@ | %d | %.0f ms | %.0f ms | +%.0f MB | +%.0f MB |",
                caso.rawValue, m.itens, m.primeira, m.mediana, m.picoMB, m.retidoMB
            ))
        }
    }

    private static func abrir(_ url: URL) throws -> ModelContainer {
        let esquema = Schema([
            ArquivoPersistido.self, TrechoPersistido.self, InsightPersistido.self,
            NotaPersistida.self, EspacoPersistido.self,
        ])
        return try ModelContainer(
            for: esquema,
            configurations: [ModelConfiguration("Medicao", schema: esquema, url: url, cloudKitDatabase: .none)]
        )
    }

    private static func medir(_ caso: Caso, banco: URL, vezes: Int) async throws -> Medida {
        let repo = SwiftDataRepository(modelContainer: try abrir(banco))
        // Abrir o banco custa o mesmo nos dois caminhos: uma consulta vazia o tira da conta.
        _ = try await repo.listar(espaco: EspacoID())
        let antes = memoria()
        var medida = Medida()
        var tempos: [Double] = []
        for vez in 0..<vezes {
            let relogio = ContinuousClock()
            let inicio = relogio.now
            let resultado = try await executar(caso, repo)
            let gasto = (relogio.now - inicio).components
            tempos.append(Double(gasto.seconds) * 1_000 + Double(gasto.attoseconds) / 1e15)
            guard vez == 0 else { continue }
            medida.itens = resultado.count
            medida.primeira = tempos[0]
            let depois = memoria()
            medida.picoMB = depois.pico - antes.atual
            medida.retidoMB = withExtendedLifetime(resultado) { depois.atual - antes.atual }
        }
        medida.mediana = tempos.sorted()[tempos.count / 2]
        return medida
    }

    private static func executar(_ caso: Caso, _ repo: SwiftDataRepository) async throws -> [any Sendable] {
        switch caso {
        case .listaAntes: try await repo.listarParaBiblioteca(espaco: espaco)
        case .lista: try await repo.listarCartoes(espaco: espaco)
        case .buscaComumAntes: try await repo.buscar(termo: "prazo", espaco: espaco)
        case .buscaComum: try await repo.buscarCartoes(termo: "prazo", espaco: espaco)
        case .buscaRaraAntes: try await repo.buscar(termo: "jabuticaba", espaco: espaco)
        case .buscaRara: try await repo.buscarCartoes(termo: "jabuticaba", espaco: espaco)
        case .buscaVaziaAntes: try await repo.buscar(termo: "xilofone", espaco: espaco)
        case .buscaVazia: try await repo.buscarCartoes(termo: "xilofone", espaco: espaco)
        case .buscaLetraAntes: try await repo.buscar(termo: "a", espaco: espaco)
        case .buscaLetra: try await repo.buscarCartoes(termo: "a", espaco: espaco)
        }
    }

    private static func medirEmOutroProcesso(_ caso: Caso, banco: URL) throws -> Medida {
        let processo = Process()
        processo.executableURL = Bundle.main.executableURL
        processo.arguments = ["biblioteca", "--caso", caso.rawValue, "--banco", banco.path]
        let saida = Pipe()
        processo.standardOutput = saida
        processo.standardError = FileHandle.nullDevice
        try processo.run()
        let dados = saida.fileHandleForReading.readDataToEndOfFile()
        processo.waitUntilExit()
        return try JSONDecoder().decode(Medida.self, from: dados)
    }

    /// Memória física do processo, agora e no pico, em MB.
    private static func memoria() -> (atual: Double, pico: Double) {
        var info = task_vm_info_data_t()
        var contagem = mach_msg_type_number_t(
            MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size
        )
        _ = withUnsafeMutablePointer(to: &info) { ponteiro in
            ponteiro.withMemoryRebound(to: integer_t.self, capacity: Int(contagem)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &contagem)
            }
        }
        return (Double(info.phys_footprint) / 1_048_576, Double(info.ledger_phys_footprint_peak) / 1_048_576)
    }

    // MARK: - Biblioteca sintética

    private static let frases = [
        "Bom dia, pessoal. Hoje a gente precisa fechar o que falta para o lançamento da versão nova.",
        "Do meu lado, a tela de abertura ficou pronta ontem e já está no teste interno.",
        "Combinado. Então o prazo de tudo é sexta, às seis da tarde. Depois disso não entra mais nada.",
        "Hoje é tudo no caderno. Quando enche de encomenda, alguém esquece de anotar o horário da retirada.",
        "O limite por horário. Se eu souber que lotou, eu já ofereço outro horário para o cliente.",
        "Montem a tabela com os conjuntos first e follow. Quem errar o follow erra a tabela inteira.",
        "Uso mais para falar com meus netos. Áudio, porque digitar me cansa a vista.",
        "Concordo. Mas a revisão de código atrasou, porque todo mundo deixou para sexta.",
        "Coloca, com a base de dados usada. Sem isso os números não são comparáveis.",
    ]

    private static func semear(_ banco: URL, conversas: Int, falas: Int) async throws {
        let repo = SwiftDataRepository(modelContainer: try abrir(banco))
        for i in 0..<conversas {
            var cursor = 0.0
            let trechos = (0..<falas).map { j -> Trecho in
                var texto = frases[(i * 7 + j) % frases.count]
                if i == conversas - 3, j == falas - 4 { texto += " O fornecedor de jabuticaba confirmou." }
                let inicio = cursor
                let palavras = texto.split(separator: " ").map { palavra -> Palavra in
                    defer { cursor += 0.4 }
                    return Palavra(
                        start: cursor, end: cursor + 0.36, texto: String(palavra),
                        confianca: 0.94, falanteAcustico: "S\(j % 3 + 1)"
                    )
                }
                defer { cursor += 0.6 }
                return Trecho(start: inicio, end: cursor, texto: texto, speaker: Speaker.eu, palavras: palavras)
            }
            let id = ArquivoID()
            // Uma em cada seis sem resumo: a prévia dela vem da primeira fala.
            let resumo = i % 6 == 2 ? nil : Resumo(
                titulo: "Acompanhamento nº \(i + 1)",
                visaoGeral: "O time revisou o que falta para a versão nova. A tela de abertura está pronta e em "
                    + "teste interno. O texto da loja depende da revisão e as capturas dependem do texto.",
                temas: [Tema(titulo: "Texto da loja", detalhe: "Escrito; falta a revisão.")],
                proximosPassos: [ProximoPasso(descricao: "Revisar o texto", responsavel: "Marina")]
            )
            try await repo.salvar(Arquivo(
                id: id, titulo: "Conversa \(i + 1)",
                criadoEm: Date(timeIntervalSinceReferenceDate: 800_000_000 - Double(i) * 25_200),
                duracao: cursor, pastaRelativa: Armazenamento.caminhoRelativo(id: id.rawValue), espaco: espaco,
                trechos: trechos,
                notas: i % 5 == 0 ? [NotaDaConversa(texto: "Voltar aqui depois", start: 30)] : [],
                resumo: resumo, engineTranscricao: TranscricaoApple.identificador
            ))
        }
    }
}
