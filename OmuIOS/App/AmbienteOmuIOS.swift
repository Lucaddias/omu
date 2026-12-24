import Foundation
import PapagaioCore

/// Onde o app guarda as coisas e o que ele tem permissão de tocar.
///
/// Existe para os testes e as capturas de tela rodarem numa biblioteca à
/// parte, sem iCloud e sem encostar nas conversas de verdade.
@MainActor
struct AmbienteOmuIOS {
    /// Cenários de conversas prontas, só em Debug.
    enum Semente: String, Sendable, CaseIterable {
        /// Biblioteca vazia: primeiro uso.
        case vazia
        /// Conversas com resumo, sem resumo, esperando e sem áudio, em várias datas e pastas.
        case padrao
        /// Trezentas conversas longas (mais de um ano de reuniões), para medir desempenho.
        case grande
    }

    /// Raiz de `Gravacoes/` e `Models/`.
    var raiz: URL
    var defaults: UserDefaults
    /// Nome do banco do SwiftData; o de testes nunca é o real.
    var nomeDoBanco: String
    /// `nil` desliga o espelho do iCloud e o envio de áudio.
    var containerDoICloud: String?
    var semente: Semente?
    /// Segura a tela de abertura por este tempo além da carga real, para ver e testar o estado.
    var atrasoDaAbertura: TimeInterval
    /// Pula a animação de abertura (testes de interface que não são sobre ela).
    var semAnimacaoDeAbertura: Bool
    /// Simula falha ao abrir o banco, para testar o estado de erro.
    var falhaAoAbrir: Bool
    /// Gravador de mentira: gera voz sintética em vez de usar o microfone.
    var gravadorSimulado: Bool
    var emTeste: Bool

    static let containerDoICloudReal = "iCloud.com.papagaio.Papagaio"

    static var real: AmbienteOmuIOS {
        AmbienteOmuIOS(
            raiz: suporte.appendingPathComponent(Armazenamento.pastaRaiz, isDirectory: true),
            defaults: .standard,
            nomeDoBanco: "Papagaio",
            containerDoICloud: containerDoICloudReal,
            semente: nil,
            atrasoDaAbertura: 0,
            semAnimacaoDeAbertura: false,
            falhaAoAbrir: false,
            gravadorSimulado: false,
            emTeste: false
        )
    }

    /// Em Debug, `-OmuTeste` isola a biblioteca; os outros argumentos escolhem o cenário:
    /// `-OmuSemente padrao|grande|vazia`, `-OmuManterDados`, `-OmuAtrasoDaAbertura 3`,
    /// `-OmuSemAbertura`, `-OmuFalhaAoAbrir`, `-OmuGravadorSimulado`.
    static func atual(argumentos: [String] = ProcessInfo.processInfo.arguments) -> AmbienteOmuIOS {
        #if DEBUG
        guard argumentos.contains("-OmuTeste") else { return .real }
        func valor(_ nome: String) -> String? {
            guard let indice = argumentos.firstIndex(of: nome), indice + 1 < argumentos.count else { return nil }
            return argumentos[indice + 1]
        }
        let manter = argumentos.contains("-OmuManterDados")
        return .deTeste(
            identificador: "OmuTeste",
            semente: manter ? nil : valor("-OmuSemente").flatMap(Semente.init(rawValue:)),
            limpar: !manter,
            atrasoDaAbertura: valor("-OmuAtrasoDaAbertura").flatMap(TimeInterval.init) ?? 0,
            semAnimacaoDeAbertura: argumentos.contains("-OmuSemAbertura"),
            falhaAoAbrir: argumentos.contains("-OmuFalhaAoAbrir"),
            gravadorSimulado: argumentos.contains("-OmuGravadorSimulado")
        )
        #else
        return .real
        #endif
    }

    #if DEBUG
    static func deTeste(
        identificador: String = "OmuTeste-\(UUID().uuidString)",
        semente: Semente? = nil,
        limpar: Bool = true,
        atrasoDaAbertura: TimeInterval = 0,
        semAnimacaoDeAbertura: Bool = true,
        falhaAoAbrir: Bool = false,
        gravadorSimulado: Bool = true
    ) -> AmbienteOmuIOS {
        let raiz = suporte.appendingPathComponent(identificador, isDirectory: true)
        let defaults = UserDefaults(suiteName: identificador) ?? .standard
        if limpar {
            try? FileManager.default.removeItem(at: raiz)
            for sufixo in ["", "-shm", "-wal"] {
                try? FileManager.default.removeItem(at: suporte.appendingPathComponent("\(identificador).store\(sufixo)"))
            }
            defaults.removePersistentDomain(forName: identificador)
        }
        return AmbienteOmuIOS(
            raiz: raiz,
            defaults: defaults,
            nomeDoBanco: identificador,
            containerDoICloud: nil,
            semente: semente,
            atrasoDaAbertura: atrasoDaAbertura,
            semAnimacaoDeAbertura: semAnimacaoDeAbertura,
            falhaAoAbrir: falhaAoAbrir,
            gravadorSimulado: gravadorSimulado,
            emTeste: true
        )
    }
    #endif

    private static var suporte: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
    }
}
