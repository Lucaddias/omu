#if DEBUG
import Foundation
import Testing
@testable import PapagaioCore

@Test("ABR soma cabeçalhos e corpos, incluindo redirecionamentos, sem contar cache local")
func contarBytesDeRede() {
    var total = ContagemHTTP()
    for origem in [URLSessionTaskMetrics.ResourceFetchType.networkLoad, .networkLoad, .localCache, .unknown] {
        total.registrar(origem: origem, cabecalhoRecebido: 20, corpoRecebido: 100,
                        cabecalhoEnviado: 12, corpoEnviado: 5)
    }
    total.registrar(origem: .networkLoad, cabecalhoRecebido: -1, corpoRecebido: 1,
                    cabecalhoEnviado: 0, corpoEnviado: 0)
    #expect(total == ContagemHTTP(rx: 240, tx: 34, rede: 2, cache: 1, incompletas: 2))
}

@Test("ABR mede bytes HTTP transferidos e valida o download sem repetir a rede",
      .enabled(if: ProcessInfo.processInfo.environment["OMU_ABR_PORTA"] != nil))
func medirHTTPRealEmLoopback() async throws {
    let porta = try #require(UInt16(ProcessInfo.processInfo.environment["OMU_ABR_PORTA"] ?? ""))
    let raiz = try #require(URL(string: "http://127.0.0.1:\(porta)"))
    let sessao = URLSession(configuration: .ephemeral)
    defer { sessao.invalidateAndCancel() }
    let inicial = MedidorHTTP.total(.calendar)
    let (dados, _) = try await sessao.dadosMedidos(
        for: URLRequest(url: raiz.appendingPathComponent("redirecionar")), canal: .calendar
    )
    #expect(dados == Data(repeating: 65, count: 65536))
    let depois = MedidorHTTP.total(.calendar)
    #expect(depois.rede - inicial.rede == 2)
    #expect(depois.incompletas == inicial.incompletas)
    #expect(depois.tx > inicial.tx)
    #expect(depois.rx > inicial.rx && depois.rx - inicial.rx < dados.count)
    print("ABR HTTP gzip e redirecionamento rx=\(depois.rx - inicial.rx) tx=\(depois.tx - inicial.tx)")

    let pasta = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: pasta) }
    let modelo = PesoDeModelo(nomeArquivo: "fixture.bin", bytes: 65536,
                              sha256: "156c38442089c1323d3e3ba549a6ac24341c47e8b6367bec4740c9b8c865826e",
                              url: raiz.appendingPathComponent("modelo"))
    let download = DownloadDeModelos(pastaDeModelos: pasta, sessao: sessao)
    let antes = MedidorHTTP.total(.modelos)
    let destino = try await download.baixar(modelo)
    let primeiro = MedidorHTTP.total(.modelos)
    #expect(primeiro.rede - antes.rede == 1)
    #expect(primeiro.rx - antes.rx >= modelo.bytes)
    #expect(primeiro.tx > antes.tx)
    #expect(try await download.baixar(modelo) == destino)
    #expect(MedidorHTTP.total(.modelos) == primeiro)
    print("ABR HTTP modelo rx=\(primeiro.rx - antes.rx) tx=\(primeiro.tx - antes.tx)")

    try FileManager.default.removeItem(at: destino)
    try dados.prefix(32768).write(to: destino.appendingPathExtension("parcial"))
    let retomado = try await download.baixar(modelo)
    #expect(try Data(contentsOf: retomado) == dados)
    let fim = MedidorHTTP.total(.modelos)
    #expect(fim.rede - primeiro.rede == 1)
    #expect(fim.incompletas == antes.incompletas)
    #expect(fim.rx - primeiro.rx >= 32768 && fim.rx - primeiro.rx < 33792)
    print("ABR HTTP retomada rx=\(fim.rx - primeiro.rx) tx=\(fim.tx - primeiro.tx)")
}
#endif
