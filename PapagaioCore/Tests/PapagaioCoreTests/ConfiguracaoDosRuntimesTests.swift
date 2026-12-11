import Darwin
import Foundation
import LlamaRuntime
import Testing
import WhisperRuntime

@Test("Os runtimes consultam a contagem de núcleos de desempenho do sistema")
func threadsDeInferenciaDosRuntimes() {
    var nucleos: Int32 = 0
    var tamanho = MemoryLayout<Int32>.size
    let resultado = sysctlbyname("hw.perflevel0.physicalcpu", &nucleos, &tamanho, nil, 0)
    let esperado = resultado == 0 && tamanho == MemoryLayout<Int32>.size && nucleos > 0
        ? nucleos
        : Int32(max(1, ProcessInfo.processInfo.activeProcessorCount - 2))

    #expect(WhisperRuntime.threadsParaPCores == esperado)
    #expect(LlamaRuntime.threadsParaPCores == esperado)
}

@Test("Os runtimes reservam dois processadores no fallback e usam pelo menos uma thread",
      arguments: [(1, Int32(1)), (2, Int32(1)), (3, Int32(1)), (10, Int32(8))])
func fallbackDeThreadsDosRuntimes(processadoresAtivos: Int, esperado: Int32) {
    let chaveInexistente = "hw.omu_teste_chave_inexistente"

    let whisper = WhisperRuntime.detectarThreads(chave: chaveInexistente, processadoresAtivos: processadoresAtivos)
    let llama = LlamaRuntime.detectarThreads(chave: chaveInexistente, processadoresAtivos: processadoresAtivos)
    #expect(whisper == esperado)
    #expect(llama == esperado)
}
