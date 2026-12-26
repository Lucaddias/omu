import Foundation
import PapagaioCore

/// Da captura, só o que o gravador do Mac usa.
@MainActor
protocol SessaoDeGravacaoDoMac: AnyObject {
    var id: UUID { get }
    var tempoDecorrido: TimeInterval { get }
    /// O sistema encerrou a gravação sozinho.
    var interrompida: Bool { get }
    var nivelNoMicrofone: Float { get }
    var nivelNoSistema: Float { get }
    var idiomaDaPrevia: Locale { get set }
    var aoTranscreverAoVivo: (@MainActor @Sendable (String) -> Void)? { get set }

    func iniciar() async throws
    func pausar() async
    func continuar() async
    func parar() async -> SessaoGravacao.Resultado
    func descartar() async
}

extension SessaoGravacao: SessaoDeGravacaoDoMac {
    var nivelNoMicrofone: Float { nivelMicrofone.normalizado }
    var nivelNoSistema: Float { nivelSistema.normalizado }
}
