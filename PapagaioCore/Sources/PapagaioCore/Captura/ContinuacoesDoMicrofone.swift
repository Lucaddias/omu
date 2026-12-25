import Foundation

/// As partes de uma gravação interrompida pelo sistema: `microfone.wav`, `microfone-2.wav`, …
///
/// Cada retomada grava num arquivo novo porque o `AVAudioRecorder` sempre começa o dele do zero: apontá-lo de
/// novo para o `microfone.wav` apagaria o que já estava gravado. No fim, tudo volta para o `microfone.wav`,
/// que é o único que o resto do app conhece.
public enum ContinuacoesDoMicrofone {
    /// Onde gravar a próxima parte.
    static func proxima(em pasta: URL) -> URL {
        let ultima = listar(em: pasta).last.flatMap(numero(de:)) ?? 1
        return pasta.appendingPathComponent("microfone-\(ultima + 1).wav")
    }

    /// Na ordem em que foram gravadas.
    static func listar(em pasta: URL) -> [URL] {
        (try? ler(pasta)) ?? []
    }

    /// Pasta que não existe não tem partes. Pasta que não abre é erro: concluir que não há nada nela jogaria
    /// fora o resto da reunião.
    private static func ler(_ pasta: URL) throws -> [URL] {
        let conteudo: [URL]
        do {
            conteudo = try FileManager.default.contentsOfDirectory(at: pasta, includingPropertiesForKeys: nil)
        } catch let erro as CocoaError where erro.code == .fileReadNoSuchFile {
            return []
        }
        return conteudo
            .compactMap { url in numero(de: url).map { (numero: $0, url: url) } }
            .sorted { $0.numero < $1.numero }
            .map(\.url)
    }

    private static func numero(de url: URL) -> Int? {
        let nome = url.lastPathComponent
        guard nome.hasPrefix("microfone-"), nome.hasSuffix(".wav") else { return nil }
        return Int(nome.dropFirst("microfone-".count).dropLast(".wav".count))
    }

    /// Espaço que a junção vai precisar além do já ocupado.
    static func bytes(em pasta: URL) -> Int64 {
        listar(em: pasta).reduce(0) { total, url in
            total + Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
    }

    /// Há áudio que ainda não voltou para o `microfone.wav`, ou não dá para saber.
    public static func pendentes(em pasta: URL) -> Bool {
        (try? ler(pasta))?.isEmpty != true
    }

    /// Sobrou na pasta áudio que não deu para ler. Ela não pode ser apagada como gravação curta.
    public static func temIlegivel(em pasta: URL) -> Bool {
        let conteudo = (try? FileManager.default.contentsOfDirectory(atPath: pasta.path)) ?? []
        return conteudo.contains { $0.hasSuffix(".ilegivel") }
    }

    /// Acrescenta as continuações ao `microfone.wav`, na ordem, e as apaga. Sem continuação, não faz nada.
    ///
    /// Pode parar em qualquer ponto (app encerrado, disco cheio) e ser chamada de novo: nada se perde e nada
    /// entra duas vezes. Se lançar erro, as partes que faltam continuam na pasta.
    @discardableResult
    public static func juntar(em pasta: URL) throws -> Bool {
        let continuacoes = try ler(pasta)
        guard !continuacoes.isEmpty else { return false }
        let destino = pasta.appendingPathComponent(Armazenamento.Nome.microfone)
        for parte in continuacoes {
            try acrescentar(parte, a: destino)
            // Pode já ter virado o próprio `microfone.wav`.
            if FileManager.default.fileExists(atPath: parte.path) { try FileManager.default.removeItem(at: parte) }
            Recibo.apagar(em: pasta)
        }
        return true
    }

    /// Escrito antes de a parte entrar: de onde até onde ela vai ocupar o `microfone.wav`. Se o app fechar no
    /// meio, diz à chamada seguinte se a parte já entrou ou de onde recomeçar.
    private struct Recibo: Codable {
        let parte: String
        let inicio: UInt64
        let fim: UInt64

        private static func url(em pasta: URL) -> URL { pasta.appendingPathComponent("microfone.juncao") }

        func guardar(em pasta: URL) throws {
            try JSONEncoder().encode(self).write(to: Self.url(em: pasta), options: .atomic)
        }

        static func apagar(em pasta: URL) {
            try? FileManager.default.removeItem(at: url(em: pasta))
        }

        /// O recibo desta parte, se a junção dela chegou a começar.
        static func ler(de parte: URL) -> Recibo? {
            (try? Data(contentsOf: url(em: parte.deletingLastPathComponent())))
                .flatMap { try? JSONDecoder().decode(Recibo.self, from: $0) }
                .flatMap { $0.parte == parte.lastPathComponent ? $0 : nil }
        }
    }

    /// Um arquivo com o cabeçalho estragado ainda tem as amostras. Sai do caminho com outro nome, sem ser
    /// apagado; só some o que nem cabeçalho completo tem.
    private static func porDeLado(_ arquivo: URL) throws {
        let tamanho = try FileManager.default.attributesOfItem(atPath: arquivo.path)[.size] as? Int ?? 0
        guard tamanho > cabecalhoMinimo else { return try FileManager.default.removeItem(at: arquivo) }
        let nome = arquivo.deletingPathExtension().lastPathComponent
        try FileManager.default.moveItem(
            at: arquivo,
            to: arquivo.deletingLastPathComponent().appendingPathComponent("\(nome)-\(UUID().uuidString).ilegivel")
        )
    }

    private static let cabecalhoMinimo = 44

    private static func acrescentar(_ parte: URL, a destino: URL) throws {
        try ReparoDeWAV.acertarCabecalho(parte)
        let origem = try FileHandle(forReadingFrom: parte)
        defer { try? origem.close() }
        guard let dados = try ReparoDeWAV.blocoDeDados(origem) else { return try porDeLado(parte) }
        // Parte sem áudio nenhum: não há o que acrescentar.
        guard dados.tamanho >= 2 else { return }

        guard FileManager.default.fileExists(atPath: destino.path) else {
            // Renomear é um passo só: ou a parte já é o `microfone.wav`, ou ainda é a parte.
            return try FileManager.default.moveItem(at: parte, to: destino)
        }
        let recibo = Recibo.ler(de: parte)
        // Com recibo, o tamanho declarado é o que vale: acertá-lo pelo arquivo contaria a cópia pela metade.
        if recibo == nil { try ReparoDeWAV.acertarCabecalho(destino) }

        // Erro ao abrir para tudo aqui. Um arquivo que não abre agora (aparelho bloqueado, por exemplo) não é
        // um arquivo sem áudio, e não pode dar lugar à parte.
        let saida = try FileHandle(forUpdating: destino)
        defer { try? saida.close() }
        guard let alvo = try ReparoDeWAV.blocoDeDados(saida) else {
            try porDeLado(destino)
            return try FileManager.default.moveItem(at: parte, to: destino)
        }
        let declarado = alvo.inicio + UInt64(alvo.tamanho)
        if let recibo, declarado == recibo.fim { return }

        // O cabeçalho só passa a contar os bytes novos no fim. O que houver depois do começo é de uma junção que
        // não terminou, e é refeito.
        let inicio = recibo?.inicio ?? alvo.inicio + UInt64(alvo.tamanho & ~1)
        let tamanho = Int(dados.tamanho & ~1)
        try Recibo(parte: parte.lastPathComponent, inicio: inicio, fim: inicio + UInt64(tamanho))
            .guardar(em: destino.deletingLastPathComponent())
        try saida.truncate(atOffset: inicio)
        try saida.seek(toOffset: inicio)
        try origem.seek(toOffset: dados.inicio)
        var restante = tamanho
        while restante > 0 {
            guard let bloco = try origem.read(upToCount: min(restante, 1 << 20)), !bloco.isEmpty else {
                throw ErroCaptura.arquivoInvalido("\(parte.lastPathComponent) terminou antes da hora")
            }
            try saida.write(contentsOf: bloco)
            restante -= bloco.count
        }
        try saida.synchronize()
        try ReparoDeWAV.escreverTamanhos(saida, dados: alvo.inicio, fim: inicio + UInt64(tamanho))
    }
}
