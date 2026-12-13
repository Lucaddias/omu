import Foundation

/// Combina, entre os aparelhos da mesma conta do iCloud, qual é o espaço
/// pessoal da biblioteca.
///
/// Cada aparelho criava o próprio `EspacoID` pessoal, aleatório. Com o banco
/// espelhado no iCloud, as conversas de um aparelho chegariam aos outros num
/// espaço que ninguém lista. O primeiro aparelho publica o seu espaço no
/// armazenamento chave-valor do iCloud; os outros adotam esse espaço e movem
/// para ele as conversas locais.
///
/// A exclusão da conta continua criando um espaço novo: o aparelho que exclui
/// publica o espaço novo, e os outros o adotam na próxima abertura.
public enum EspacoPessoalNoICloud {
    public static let chave = "omu.espacoPessoal"

    public enum Decisao: Equatable, Sendable {
        /// O espaço local já é o comum.
        case manter
        /// Ainda não há espaço comum (ou o anunciado foi excluído aqui):
        /// este aparelho publica o seu.
        case publicar(EspacoID)
        /// Outro aparelho já publicou: as conversas locais passam para ele.
        case adotar(EspacoID)
    }

    public static func decidir(
        local: EspacoID,
        compartilhado: String?,
        excluidos: Set<EspacoID> = []
    ) -> Decisao {
        guard let compartilhado, let uuid = UUID(uuidString: compartilhado) else {
            return .publicar(local)
        }
        let remoto = EspacoID(rawValue: uuid)
        if remoto == local { return .manter }
        if excluidos.contains(remoto) { return .publicar(local) }
        return .adotar(remoto)
    }

    /// Valor anunciado no iCloud. `nil` sem conta, sem o entitlement de
    /// chave-valor ou antes da primeira sincronização deste aparelho.
    public static func lerCompartilhado() -> String? {
        let armazem = NSUbiquitousKeyValueStore.default
        armazem.synchronize()
        return armazem.string(forKey: chave)
    }

    public static func publicar(_ espaco: EspacoID) {
        let armazem = NSUbiquitousKeyValueStore.default
        armazem.set(espaco.rawValue.uuidString, forKey: chave)
        armazem.synchronize()
    }
}
