import Foundation

/// Conserta o cabeçalho de um WAV cuja gravação não foi fechada. O `AVAudioRecorder` só escreve os
/// tamanhos definitivos (`RIFF` e `data`) ao parar. Aqui os dois campos são reescritos com o tamanho real,
/// sem tocar nas amostras.
public enum ReparoDeWAV {
    /// Também devolve ao `microfone.wav` as partes de uma gravação que o sistema interrompeu e o app não
    /// chegou a concluir.
    /// - Returns: `true` se o arquivo foi alterado; `false` se já estava
    ///   coerente ou se não é um WAV reconhecível (nesse caso nada é escrito).
    @discardableResult
    public static func reparar(_ url: URL) throws -> Bool {
        #if os(watchOS)
        return try acertarCabecalho(url)
        #else
        let juntou = url.lastPathComponent == Armazenamento.Nome.microfone
            ? try ContinuacoesDoMicrofone.juntar(em: url.deletingLastPathComponent())
            : false
        let acertou = try acertarCabecalho(url)
        return juntou || acertou
        #endif
    }

    @discardableResult
    static func acertarCabecalho(_ url: URL) throws -> Bool {
        let arquivo = try FileHandle(forUpdating: url)
        defer { try? arquivo.close() }

        guard let dados = try blocoDeDados(arquivo) else { return false }
        let tamanho = try arquivo.seekToEnd()
        let real = tamanho - dados.inicio
        let fimDeclarado = dados.inicio + UInt64(dados.tamanho)
        var alterado = false

        // Corrige tamanhos zero ou maiores que o arquivo. Um data menor pode ser válido se houver outros
        // blocos.
        let dadosIncoerentes = (dados.tamanho == 0 && real > 0) || fimDeclarado > tamanho
        if dadosIncoerentes {
            try arquivo.seek(toOffset: dados.inicio - 4)
            try arquivo.write(contentsOf: bytes(UInt32(clamping: real)))
            alterado = true
        }

        try arquivo.seek(toOffset: 4)
        let riffDeclarado = inteiro(try arquivo.read(upToCount: 4) ?? Data())
        let riffEsperado = UInt32(clamping: tamanho - 8)
        if alterado || riffDeclarado == 0 {
            if riffDeclarado != riffEsperado {
                try arquivo.seek(toOffset: 4)
                try arquivo.write(contentsOf: bytes(riffEsperado))
                alterado = true
            }
        }
        if alterado { try arquivo.synchronize() }
        return alterado
    }

    /// Onde começa o áudio e quantos bytes o cabeçalho declara. `nil` se não for um WAV.
    static func blocoDeDados(_ arquivo: FileHandle) throws -> (inicio: UInt64, tamanho: UInt32)? {
        let tamanho = try arquivo.seekToEnd()
        guard tamanho >= 12 else { return nil }
        try arquivo.seek(toOffset: 0)
        guard let inicio = try arquivo.read(upToCount: 12), inicio.count == 12,
              String(decoding: inicio[0..<4], as: UTF8.self) == "RIFF",
              String(decoding: inicio[8..<12], as: UTF8.self) == "WAVE"
        else { return nil }

        // Percorre os blocos até o `data`. O gravador costuma pôr um bloco de
        // enchimento (`FLLR`) antes dele, então o áudio não começa no byte 44.
        var posicao: UInt64 = 12
        while posicao + 8 <= tamanho {
            try arquivo.seek(toOffset: posicao)
            guard let cabecalho = try arquivo.read(upToCount: 8), cabecalho.count == 8 else { break }
            let nome = String(decoding: cabecalho[cabecalho.startIndex..<cabecalho.startIndex + 4], as: UTF8.self)
            let declarado = inteiro(cabecalho.suffix(4))
            if nome == "data" { return (posicao + 8, declarado) }
            // Blocos têm tamanho par: um byte de preenchimento quando ímpar.
            posicao += 8 + UInt64(declarado) + UInt64(declarado & 1)
        }
        return nil
    }

    /// Declara que o áudio vai de `dados` até `fim`, onde o arquivo termina.
    static func escreverTamanhos(_ arquivo: FileHandle, dados: UInt64, fim: UInt64) throws {
        try arquivo.seek(toOffset: 4)
        try arquivo.write(contentsOf: bytes(UInt32(clamping: fim - 8)))
        try arquivo.seek(toOffset: dados - 4)
        try arquivo.write(contentsOf: bytes(UInt32(clamping: fim - dados)))
        try arquivo.synchronize()
    }

    private static func inteiro(_ dados: Data) -> UInt32 {
        dados.reversed().reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
    }

    private static func bytes(_ valor: UInt32) -> Data {
        Data([0, 8, 16, 24].map { UInt8((valor >> $0) & 0xFF) })
    }
}
