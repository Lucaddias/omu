import Foundation
#if OMU_PERF
import Dispatch
#endif
// `internal`: o módulo C do onnxruntime não vaza para quem importa este
// target — mesma regra de isolamento de `WhisperRuntime`/`LlamaRuntime`
// (D-3.2). Só a API C atravessa esta fronteira.
internal import onnxruntime

public enum ErroOnnx: Error, CustomStringConvertible, LocalizedError, Sendable {
    /// `localizedDescription` é o que chega à tela e às notificações; sem
    /// isto ela devolvia "The operation couldn't be completed (… error N)".
    public var errorDescription: String? { description }

    case falha(String)

    public var description: String {
        switch self {
        case let .falha(mensagem): "ONNX Runtime: \(mensagem)"
        }
    }
}

/// Um tensor pronto para o `SessaoOnnx`: valores em Float32 ou Int64, com as
/// dimensões explícitas.
public enum DadosTensorOnnx: Sendable {
    case flutuante([Float], dimensoes: [Int64])
    case inteiro([Int64], dimensoes: [Int64])
}

/// Envolve uma sessão do ONNX Runtime num ator — o mesmo padrão do
/// `ContextoWhisper`: **`OrtSession` não é thread-safe**, um ator por sessão,
/// modelo residente entre chamadas e `descarregar()` sob pressão de memória.
///
/// A API é mínima de propósito: `rodar(entradas:saidas:)` é o que o Silero VAD
/// precisa, nada mais. A inferência é bloqueante e roda na CPU (o modelo de
/// VAD é minúsculo: ~0,07 ms por quadro de 32 ms medido nesta máquina).
public actor SessaoOnnx {
#if OMU_PERF
    public typealias RegistradorDeEventoPerf = @Sendable (String, TimeInterval?) -> Void
#endif
    /// Caixa em volta dos ponteiros C, pelo mesmo motivo do `ContextoWhisper`:
    /// um `deinit` não isolado não pode tocar propriedade isolada do ator.
    private final class Caixa: @unchecked Sendable {
        var api: OrtApi?
        var env: OpaquePointer?
        var opcoes: OpaquePointer?
        var memoria: OpaquePointer?
        var sessao: OpaquePointer?

        func liberar() {
            guard api != nil || env != nil else { return }
            if let sessao { api?.ReleaseSession(sessao) }
            if let opcoes { api?.ReleaseSessionOptions(opcoes) }
            if let memoria { api?.ReleaseMemoryInfo(memoria) }
            if let env { api?.ReleaseEnv(env) }
            api = nil
            env = nil
            opcoes = nil
            memoria = nil
            sessao = nil
        }

        deinit { liberar() }
    }

    private let caixa = Caixa()
    private let caminhoDoModelo: URL
#if OMU_PERF
    private let registrarEventoPerf: RegistradorDeEventoPerf?
#endif

#if OMU_PERF
    public init(modelo: URL, registrarEventoPerf: RegistradorDeEventoPerf? = nil) {
        self.caminhoDoModelo = modelo
        self.registrarEventoPerf = registrarEventoPerf
    }
#else
    public init(modelo: URL) {
        self.caminhoDoModelo = modelo
    }
#endif

    public var carregado: Bool { caixa.sessao != nil }

    /// Cria o ambiente e carrega o modelo. Idempotente.
    public func carregar() throws {
        guard caixa.sessao == nil else { return }
#if OMU_PERF
        let inicio = registrarEventoPerf == nil ? nil : DispatchTime.now().uptimeNanoseconds
        if inicio != nil { registrarEventoPerf?("model.load.start", nil) }
        var sucesso = false
        defer {
            if let inicio {
                let duracao = Double(DispatchTime.now().uptimeNanoseconds &- inicio) / 1_000_000_000
                registrarEventoPerf?(sucesso ? "model.load.end" : "model.load.error", duracao)
            }
        }
#endif

        guard let base = OrtGetApiBase(), let apiPtr = base.pointee.GetApi(24) else {
            throw ErroOnnx.falha("não foi possível obter a API 24 do ONNX Runtime")
        }
        let api = apiPtr.pointee

        var env: OpaquePointer?
        var opcoes: OpaquePointer?
        var memoria: OpaquePointer?
        // Qualquer falha daqui até a sessão existir tem de devolver o que já
        // foi criado: antes, um modelo ilegível vazava os três a cada tentativa.
        var entregue = false
        defer {
            if !entregue {
                if let opcoes { api.ReleaseSessionOptions(opcoes) }
                if let memoria { api.ReleaseMemoryInfo(memoria) }
                if let env { api.ReleaseEnv(env) }
            }
        }
        try Self.verificar(api, api.CreateEnv(ORT_LOGGING_LEVEL_WARNING, "papagaio", &env))
        try Self.verificar(api, api.CreateSessionOptions(&opcoes))
        // O modelo tem 2 MB e roda ~112 mil vezes por hora de áudio: o pool
        // padrão de threads intra-op custa mais em coordenação do que rende.
        try Self.verificar(api, api.SetIntraOpNumThreads(opcoes, 1))
        try Self.verificar(api, api.CreateCpuMemoryInfo(OrtArenaAllocator, OrtMemTypeCPU, &memoria))

        var sessao: OpaquePointer?
        var status: OpaquePointer?
        caminhoDoModelo.path.withCString { caminho in
            status = api.CreateSession(env, caminho, opcoes, &sessao)
        }
        if let status {
            let mensagem = Self.mensagemDoStatus(api, status)
            api.ReleaseStatus(status)
            throw ErroOnnx.falha(mensagem)
        }

        caixa.api = api
        caixa.env = env
        caixa.opcoes = opcoes
        caixa.memoria = memoria
        caixa.sessao = sessao
        entregue = true
#if OMU_PERF
        sucesso = true
#endif
    }

    /// Libera o modelo. Chamado sob pressão de memória — ver
    /// `CicloDeVidaDeModelos`.
    public func descarregar() {
#if OMU_PERF
        let estavaCarregada = caixa.sessao != nil
        let inicio = estavaCarregada && registrarEventoPerf != nil ? DispatchTime.now().uptimeNanoseconds : nil
        if estavaCarregada { registrarEventoPerf?("model.unload.start", nil) }
#endif
        caixa.liberar()
#if OMU_PERF
        if let inicio {
            registrarEventoPerf?(
                "model.unload.end",
                Double(DispatchTime.now().uptimeNanoseconds &- inicio) / 1_000_000_000
            )
        }
#endif
    }

    /// Roda uma inferência com os tensores dados, devolvendo os tensores de
    /// saída pedidos em `saidas` (nomes), na ordem do modelo.
    ///
    /// O `ONNX Runtime` não copia os dados de entrada: os buffers têm que
    /// sobreviver até o `Run` terminar. Aqui eles são copiados para memória
    /// própria, mantida viva pelo `defer`, e liberados no retorno.
    public func rodar(
        entradas: [String: DadosTensorOnnx],
        saidas: [String]
    ) throws -> [String: DadosTensorOnnx] {
        try carregar()
        guard let sessao = caixa.sessao, let api = caixa.api, let memoria = caixa.memoria else {
            throw ErroOnnx.falha("sessão não carregada")
        }

        var buffers: [UnsafeMutableRawPointer] = []
        var valores: [OpaquePointer?] = []
        var nomesDeEntrada: [UnsafeMutablePointer<CChar>?] = []
        var nomesDeSaida: [UnsafeMutablePointer<CChar>?] = []
        defer {
            buffers.forEach { $0.deallocate() }
            nomesDeEntrada.forEach { free($0) }
            nomesDeSaida.forEach { free($0) }
            valores.forEach { api.ReleaseValue($0) }
        }

        for (nome, tensores) in entradas {
            nomesDeEntrada.append(nome.withCString { strdup($0) })
            var valor: OpaquePointer?
            switch tensores {
            case let .flutuante(dados, dimensoes):
                let bruto = UnsafeMutableRawPointer.allocate(byteCount: dados.count * 4, alignment: 4)
                dados.withUnsafeBytes { bruto.copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
                buffers.append(bruto)
                try Self.verificar(api, api.CreateTensorWithDataAsOrtValue(
                    memoria, bruto, dados.count * 4, dimensoes, dimensoes.count,
                    ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT, &valor
                ))
            case let .inteiro(dados, dimensoes):
                let bruto = UnsafeMutableRawPointer.allocate(byteCount: dados.count * 8, alignment: 8)
                dados.withUnsafeBytes { bruto.copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
                buffers.append(bruto)
                try Self.verificar(api, api.CreateTensorWithDataAsOrtValue(
                    memoria, bruto, dados.count * 8, dimensoes, dimensoes.count,
                    ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64, &valor
                ))
            }
            valores.append(valor)
        }

        for nome in saidas {
            nomesDeSaida.append(nome.withCString { strdup($0) })
        }

        var resultados = [OpaquePointer?](repeating: nil, count: saidas.count)
        var status: OpaquePointer?
        let nomesEntradaConst: [UnsafePointer<CChar>?] = nomesDeEntrada.map { UnsafePointer($0) }
        let nomesSaidaConst: [UnsafePointer<CChar>?] = nomesDeSaida.map { UnsafePointer($0) }
        valores.withUnsafeMutableBufferPointer { valoresBrutos in
            nomesEntradaConst.withUnsafeBufferPointer { nomesE in
                nomesSaidaConst.withUnsafeBufferPointer { nomesS in
                    status = api.Run(
                        sessao, nil,
                        nomesE.baseAddress, valoresBrutos.baseAddress, valoresBrutos.count,
                        nomesS.baseAddress, nomesS.count,
                        &resultados
                    )
                }
            }
        }
        if let status {
            let mensagem = Self.mensagemDoStatus(api, status)
            api.ReleaseStatus(status)
            throw ErroOnnx.falha(mensagem)
        }
        defer { resultados.forEach { api.ReleaseValue($0) } }

        var saida: [String: DadosTensorOnnx] = [:]
        for (nome, resultado) in zip(saidas, resultados) {
            guard let resultado else { continue }
            var info: OpaquePointer?
            try Self.verificar(api, api.GetTensorTypeAndShape(resultado, &info))
            defer { api.ReleaseTensorTypeAndShapeInfo(info) }

            var tipo: ONNXTensorElementDataType = ONNX_TENSOR_ELEMENT_DATA_TYPE_UNDEFINED
            try Self.verificar(api, api.GetTensorElementType(info, &tipo))
            var quantidade: Int = 0
            try Self.verificar(api, api.GetTensorShapeElementCount(info, &quantidade))

            var dados: UnsafeMutableRawPointer?
            try Self.verificar(api, api.GetTensorMutableData(resultado, &dados))

            if tipo == ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT {
                let flutuantes = Array(
                    UnsafeBufferPointer(
                        start: dados?.assumingMemoryBound(to: Float.self), count: quantidade
                    )
                )
                saida[nome] = .flutuante(flutuantes, dimensoes: [])
            } else if tipo == ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64 {
                let inteiros = Array(
                    UnsafeBufferPointer(
                        start: dados?.assumingMemoryBound(to: Int64.self), count: quantidade
                    )
                )
                saida[nome] = .inteiro(inteiros, dimensoes: [])
            }
        }
        return saida
    }

    /// Executa inferência em lote do Silero VAD em um único salto ao ator,
    /// pré-alocando buffers de entrada/estado e nomes C estáticos uma única vez
    /// para eliminar alocações por quadro.
    public func rodarSileroLote(
        amostrasContiguas: ArraySlice<Float>,
        quantidadeDeQuadros: Int,
        tamanhoDoQuadro: Int = 512,
        contextoInicial: [Float],
        estadoInicial: [Float]
    ) throws -> (probabilidades: [Float], contextoFinal: [Float], estadoFinal: [Float]) {
        let tamanhoContexto = 64
        let tamanhoJanela = 512
        let tamanhoEntrada = tamanhoContexto + tamanhoJanela // 576
        let tamanhoEstado = 2 * 1 * 128 // 256

        guard quantidadeDeQuadros >= 0 else {
            throw ErroOnnx.falha("quantidade de quadros inválida: \(quantidadeDeQuadros)")
        }
        guard tamanhoDoQuadro > 0 else {
            throw ErroOnnx.falha("tamanho do quadro inválido: \(tamanhoDoQuadro)")
        }
        guard contextoInicial.count == tamanhoContexto else {
            throw ErroOnnx.falha("contexto inicial deve ter \(tamanhoContexto) amostras")
        }
        guard estadoInicial.count == tamanhoEstado else {
            throw ErroOnnx.falha("estado inicial deve ter \(tamanhoEstado) elementos")
        }
        guard quantidadeDeQuadros > 0 else {
            return ([], contextoInicial, estadoInicial)
        }

        try carregar()
        guard let sessao = caixa.sessao, let api = caixa.api, let memoria = caixa.memoria else {
            throw ErroOnnx.falha("sessão não carregada")
        }

        let inputBuffer = UnsafeMutablePointer<Float>.allocate(capacity: tamanhoEntrada)
        let stateBuffer = UnsafeMutablePointer<Float>.allocate(capacity: tamanhoEstado)
        let srBuffer = UnsafeMutablePointer<Int64>.allocate(capacity: 1)
        let resultadosPtr = UnsafeMutablePointer<OpaquePointer?>.allocate(capacity: 2)
        inputBuffer.initialize(repeating: 0, count: tamanhoEntrada)
        stateBuffer.initialize(repeating: 0, count: tamanhoEstado)
        srBuffer.initialize(to: 16_000)
        resultadosPtr.initialize(repeating: nil, count: 2)
        defer {
            resultadosPtr.deallocate()
            srBuffer.deallocate()
            stateBuffer.deallocate()
            inputBuffer.deallocate()
        }

        contextoInicial.withUnsafeBufferPointer { src in
            if let base = src.baseAddress {
                inputBuffer.update(from: base, count: tamanhoContexto)
            }
        }
        estadoInicial.withUnsafeBufferPointer { src in
            if let base = src.baseAddress {
                stateBuffer.update(from: base, count: tamanhoEstado)
            }
        }

        let dimEntrada: [Int64] = [1, Int64(tamanhoEntrada)]
        let dimEstado: [Int64] = [2, 1, 128]
        let dimSr: [Int64] = [1]

        var tensorEntrada: OpaquePointer?
        var tensorEstado: OpaquePointer?
        var tensorSr: OpaquePointer?
        defer {
            if let tensorSr { api.ReleaseValue(tensorSr) }
            if let tensorEstado { api.ReleaseValue(tensorEstado) }
            if let tensorEntrada { api.ReleaseValue(tensorEntrada) }
        }

        try Self.verificar(api, api.CreateTensorWithDataAsOrtValue(
            memoria,
            inputBuffer,
            tamanhoEntrada * MemoryLayout<Float>.size,
            dimEntrada,
            dimEntrada.count,
            ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT,
            &tensorEntrada
        ))
        try Self.verificar(api, api.CreateTensorWithDataAsOrtValue(
            memoria,
            stateBuffer,
            tamanhoEstado * MemoryLayout<Float>.size,
            dimEstado,
            dimEstado.count,
            ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT,
            &tensorEstado
        ))
        try Self.verificar(api, api.CreateTensorWithDataAsOrtValue(
            memoria,
            srBuffer,
            MemoryLayout<Int64>.size,
            dimSr,
            dimSr.count,
            ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64,
            &tensorSr
        ))

        let valoresEntrada: [OpaquePointer?] = [tensorEntrada, tensorEstado, tensorSr]
        var probabilidades: [Float] = []
        probabilidades.reserveCapacity(quantidadeDeQuadros)

        try "input".withCString { nomeInput in
            try "state".withCString { nomeState in
                try "sr".withCString { nomeSr in
                    try "output".withCString { nomeOutput in
                        try "stateN".withCString { nomeStateN in
                            let nomesEntrada: [UnsafePointer<CChar>?] = [nomeInput, nomeState, nomeSr]
                            let nomesSaida: [UnsafePointer<CChar>?] = [nomeOutput, nomeStateN]

                            try valoresEntrada.withUnsafeBufferPointer { valoresBuf in
                                try nomesEntrada.withUnsafeBufferPointer { nomesEBuf in
                                    try nomesSaida.withUnsafeBufferPointer { nomesSBuf in
                                        try amostrasContiguas.withUnsafeBufferPointer { amostrasBuf in
                                            let totalAmostras = amostrasBuf.count
                                            let origemBase = amostrasBuf.baseAddress

                                            for indiceQuadro in 0..<quantidadeDeQuadros {
                                                let inicioQuadro = indiceQuadro * tamanhoDoQuadro
                                                let fimQuadro = min(inicioQuadro + tamanhoDoQuadro, totalAmostras)
                                                guard inicioQuadro < fimQuadro, let origemBase else {
                                                    probabilidades.append(0)
                                                    continue
                                                }

                                                var maxima: Float = 0
                                                var inicioSub = inicioQuadro
                                                while inicioSub < fimQuadro {
                                                    let fimSub = min(inicioSub + tamanhoJanela, fimQuadro)
                                                    let quantidadeSub = fimSub - inicioSub

                                                    let destinoJanela = inputBuffer.advanced(by: tamanhoContexto)
                                                    destinoJanela.update(
                                                        from: origemBase.advanced(by: inicioSub),
                                                        count: quantidadeSub
                                                    )
                                                    if quantidadeSub < tamanhoJanela {
                                                        destinoJanela.advanced(by: quantidadeSub)
                                                            .update(repeating: 0, count: tamanhoJanela - quantidadeSub)
                                                    }

                                                    resultadosPtr[0] = nil
                                                    resultadosPtr[1] = nil
                                                    defer {
                                                        if let r0 = resultadosPtr[0] {
                                                            api.ReleaseValue(r0)
                                                            resultadosPtr[0] = nil
                                                        }
                                                        if let r1 = resultadosPtr[1] {
                                                            api.ReleaseValue(r1)
                                                            resultadosPtr[1] = nil
                                                        }
                                                    }

                                                    let status = api.Run(
                                                        sessao,
                                                        nil,
                                                        nomesEBuf.baseAddress,
                                                        valoresBuf.baseAddress,
                                                        valoresBuf.count,
                                                        nomesSBuf.baseAddress,
                                                        nomesSBuf.count,
                                                        resultadosPtr
                                                    )
                                                    try Self.verificar(api, status)

                                                    guard let outVal = resultadosPtr[0],
                                                          let stateNVal = resultadosPtr[1]
                                                    else {
                                                        throw ErroOnnx.falha("saída ausente na inferência do Silero VAD")
                                                    }

                                                    let prob = try Self.extrairEscalarFloat(api, de: outVal)
                                                    try Self.copiarFloatTensor(
                                                        api,
                                                        de: stateNVal,
                                                        para: stateBuffer,
                                                        quantidadeEsperada: tamanhoEstado
                                                    )

                                                    // Próximo contexto: últimas 64 amostras da janela atual (512..<576).
                                                    inputBuffer.update(
                                                        from: inputBuffer.advanced(by: tamanhoJanela),
                                                        count: tamanhoContexto
                                                    )

                                                    if prob > maxima { maxima = prob }
                                                    inicioSub = fimSub
                                                }

                                                probabilidades.append(maxima)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        let contextoFinal = Array(UnsafeBufferPointer(start: inputBuffer, count: tamanhoContexto))
        let estadoFinal = Array(UnsafeBufferPointer(start: stateBuffer, count: tamanhoEstado))
        return (probabilidades, contextoFinal, estadoFinal)
    }

    private static func extrairEscalarFloat(_ api: OrtApi, de valor: OpaquePointer) throws -> Float {
        var info: OpaquePointer?
        try verificar(api, api.GetTensorTypeAndShape(valor, &info))
        defer { api.ReleaseTensorTypeAndShapeInfo(info) }

        var tipo: ONNXTensorElementDataType = ONNX_TENSOR_ELEMENT_DATA_TYPE_UNDEFINED
        try verificar(api, api.GetTensorElementType(info, &tipo))
        guard tipo == ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT else {
            throw ErroOnnx.falha("saída output com tipo inesperado")
        }

        var quantidade: Int = 0
        try verificar(api, api.GetTensorShapeElementCount(info, &quantidade))
        guard quantidade >= 1 else {
            throw ErroOnnx.falha("saída output vazia")
        }

        var dados: UnsafeMutableRawPointer?
        try verificar(api, api.GetTensorMutableData(valor, &dados))
        guard let ponteiro = dados?.assumingMemoryBound(to: Float.self) else {
            throw ErroOnnx.falha("ponteiro de dados nulo em output")
        }
        return ponteiro[0]
    }

    private static func copiarFloatTensor(
        _ api: OrtApi,
        de valor: OpaquePointer,
        para destino: UnsafeMutablePointer<Float>,
        quantidadeEsperada: Int
    ) throws {
        var info: OpaquePointer?
        try verificar(api, api.GetTensorTypeAndShape(valor, &info))
        defer { api.ReleaseTensorTypeAndShapeInfo(info) }

        var tipo: ONNXTensorElementDataType = ONNX_TENSOR_ELEMENT_DATA_TYPE_UNDEFINED
        try verificar(api, api.GetTensorElementType(info, &tipo))
        guard tipo == ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT else {
            throw ErroOnnx.falha("saída stateN com tipo inesperado")
        }

        var quantidade: Int = 0
        try verificar(api, api.GetTensorShapeElementCount(info, &quantidade))
        guard quantidade == quantidadeEsperada else {
            throw ErroOnnx.falha("saída stateN com \(quantidade) elementos (esperado \(quantidadeEsperada))")
        }

        var dados: UnsafeMutableRawPointer?
        try verificar(api, api.GetTensorMutableData(valor, &dados))
        guard let ponteiro = dados?.assumingMemoryBound(to: Float.self) else {
            throw ErroOnnx.falha("ponteiro de dados nulo em stateN")
        }
        destino.update(from: ponteiro, count: quantidadeEsperada)
    }

    private static func verificar(_ api: OrtApi, _ status: OpaquePointer?) throws {
        if let status {
            let mensagem = mensagemDoStatus(api, status)
            api.ReleaseStatus(status)
            throw ErroOnnx.falha(mensagem)
        }
    }

    private static func mensagemDoStatus(_ api: OrtApi, _ status: OpaquePointer) -> String {
        api.GetErrorMessage(status).map { String(cString: $0) } ?? "erro desconhecido"
    }
}
