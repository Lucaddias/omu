import Foundation
import os

/// Identifica o serviço sem reter URLs, parâmetros, cabeçalhos ou conteúdo.
public enum CanalHTTP: String, Sendable {
    case calendar, oauthGoogle, oauthGranola, mcp, modelos
}

public extension URLSession {
    func dadosMedidos(for pedido: URLRequest, canal: CanalHTTP) async throws -> (Data, URLResponse) {
#if DEBUG
        if MedidorHTTP.ativo {
            return try await data(for: pedido, delegate: MedidorHTTP(canal))
        }
#endif
        return try await data(for: pedido)
    }
}

#if DEBUG
struct ContagemHTTP: Equatable, Sendable {
    var rx: Int64 = 0
    var tx: Int64 = 0
    var rede = 0
    var cache = 0
    var incompletas = 0

    mutating func registrar(
        origem: URLSessionTaskMetrics.ResourceFetchType,
        cabecalhoRecebido: Int64, corpoRecebido: Int64,
        cabecalhoEnviado: Int64, corpoEnviado: Int64
    ) {
        if origem == .localCache {
            cache += 1
            return
        }
        guard origem == .networkLoad,
              min(cabecalhoRecebido, corpoRecebido, cabecalhoEnviado, corpoEnviado) >= 0 else {
            incompletas += 1
            return
        }
        rede += 1
        rx += cabecalhoRecebido + corpoRecebido
        tx += cabecalhoEnviado + corpoEnviado
    }

    mutating func somar(_ outra: Self) {
        rx += outra.rx
        tx += outra.tx
        rede += outra.rede
        cache += outra.cache
        incompletas += outra.incompletas
    }
}

final class MedidorHTTP: NSObject, URLSessionTaskDelegate {
    static let ativo = ProcessInfo.processInfo.environment["OMU_ABR_HTTP"] == "1"
    private static let log = Logger(subsystem: "PapagaioCore", category: "ABR-HTTP")
    private static let totais = OSAllocatedUnfairLock(initialState: [CanalHTTP: ContagemHTTP]())
    private let canal: CanalHTTP

    init(_ canal: CanalHTTP) { self.canal = canal }

    static func total(_ canal: CanalHTTP) -> ContagemHTTP {
        totais.withLock { $0[canal] ?? ContagemHTTP() }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        Self.registrar(metrics, canal: canal)
    }

    static func registrar(_ metricas: URLSessionTaskMetrics, canal: CanalHTTP) {
        guard ativo else { return }
        var parcial = ContagemHTTP()
        if metricas.transactionMetrics.isEmpty { parcial.incompletas = 1 }
        for item in metricas.transactionMetrics {
            parcial.registrar(
                origem: item.resourceFetchType,
                cabecalhoRecebido: item.countOfResponseHeaderBytesReceived,
                corpoRecebido: item.countOfResponseBodyBytesReceived,
                cabecalhoEnviado: item.countOfRequestHeaderBytesSent,
                corpoEnviado: item.countOfRequestBodyBytesSent
            )
        }
        totais.withLock { [parcial] valores in
            valores[canal, default: ContagemHTTP()].somar(parcial)
            let total = valores[canal]!
            log.info("canal=\(canal.rawValue, privacy: .public) rx=\(total.rx) tx=\(total.tx) rede=\(total.rede) cache=\(total.cache) incompletas=\(total.incompletas)")
        }
    }
}
#endif
