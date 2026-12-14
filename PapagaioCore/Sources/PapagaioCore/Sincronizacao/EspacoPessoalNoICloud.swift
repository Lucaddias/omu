import Foundation

/// Publique o ID pessoal no armazenamento chave-valor do iCloud para que os aparelhos adotem e migrem para o
/// mesmo espaço. Excluir a conta publica um ID novo, adotado pelos demais na próxima abertura.
public enum EspacoPessoalNoICloud {
    public static let chave = "omu.espacoPessoal"

    public enum Decisao: Equatable, Sendable {
        /// O espaço local já é o comum.
        case manter
        /// Ainda não há espaço comum (ou o anunciado foi excluído aqui): este aparelho publica o seu.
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
