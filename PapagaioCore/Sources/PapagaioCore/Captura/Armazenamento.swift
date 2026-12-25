import Foundation

/// Guarda caminhos relativos porque o UUID do container muda entre instalações. A raiz injetável isola os
/// testes da biblioteca real.
public struct Armazenamento: Sendable {
    public static let pastaRaiz = "Papagaio"
    public static let pastaGravacoes = "Gravacoes"
    public static let pastaModelos = "Models"

    /// Raiz absoluta: `<Application Support>/Papagaio` em produção, um diretório temporário nos testes.
    public let raiz: URL

    public init(raiz: URL) {
        self.raiz = raiz
    }

    /// `~/Library/Application Support/Papagaio` — dentro do container sob sandbox.
    public static func padrao(_ fm: FileManager = .default) throws -> Armazenamento {
        let suporte = try fm.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        return Armazenamento(raiz: suporte.appendingPathComponent(pastaRaiz, isDirectory: true))
    }

    /// Caminho relativo de uma gravação: `Gravacoes/<uuid>`. É isto que vai para `Arquivo.pastaRelativa`.
    public static func caminhoRelativo(id: UUID) -> String {
        "\(pastaGravacoes)/\(id.uuidString)"
    }

    /// Cria e devolve a pasta absoluta de uma gravação.
    @discardableResult
    public func criarPastaDaGravacao(id: UUID, _ fm: FileManager = .default) throws -> URL {
        let pasta = pastaDaGravacao(id: id)
        try fm.createDirectory(at: pasta, withIntermediateDirectories: true)
        return pasta
    }

    public func pastaDaGravacao(id: UUID) -> URL {
        raiz.appendingPathComponent(Self.caminhoRelativo(id: id), isDirectory: true)
    }

    /// Onde os pesos GGUF ficam: `<raiz>/Models`. Dentro do container, e não numa pasta do usuário: sob
    /// sandbox o app não alcança `~/Documents` sem que o usuário escolha a pasta.
    public var pastaDeModelos: URL {
        raiz.appendingPathComponent(Self.pastaModelos, isDirectory: true)
    }

    /// Quanto cabe no disco para algo que a pessoa pediu, contando o que o sistema pode apagar sozinho; `nil`
    /// quando ele não diz.
    static func espacoLivre(em url: URL) -> Int64? {
        // A pasta pode ainda não existir: vale o volume de quem já existe acima dela.
        var existente = url
        while !FileManager.default.fileExists(atPath: existente.path), existente.pathComponents.count > 1 {
            existente.deleteLastPathComponent()
        }
        let valores = try? existente.resourceValues(forKeys: [
            .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey,
        ])
        return espacoLivre(
            podendoApagar: valores?.volumeAvailableCapacityForImportantUsage,
            semApagar: valores?.volumeAvailableCapacity
        )
    }

    /// A primeira leitura vem zerada em disco externo, e no interno quando o serviço que a calcula falha, mesmo
    /// com espaço de sobra. Por isso vale a maior.
    static func espacoLivre(podendoApagar: Int64?, semApagar: Int?) -> Int64? {
        [podendoApagar, semApagar.map(Int64.init)].compactMap(\.self).max()
    }

    /// Resolve um caminho relativo guardado no modelo para a URL absoluta de agora.
    public func resolver(relativo: String) -> URL {
        raiz.appendingPathComponent(relativo, isDirectory: true)
    }

    /// Use para escritas, cópias e exclusões a partir do banco. Recusa vazio, absoluto e travessia para
    /// impedir operações sobre a raiz ou fora dela.
    public func resolverSeguro(relativo: String) throws -> URL {
        let partes = relativo.split(separator: "/", omittingEmptySubsequences: false)
        guard !relativo.isEmpty,
              !relativo.hasPrefix("/"),
              !partes.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." })
        else {
            throw ErroArmazenamento.caminhoRelativoInvalido(relativo)
        }

        let base = raiz.standardizedFileURL.pathComponents
        let resolvido = resolver(relativo: relativo).standardizedFileURL
        let componentes = resolvido.pathComponents
        guard componentes.count > base.count,
              Array(componentes.prefix(base.count)) == base
        else {
            throw ErroArmazenamento.caminhoRelativoInvalido(relativo)
        }
        return resolvido
    }

    /// Cria a pasta da gravação e devolve a URL absoluta de um arquivo de
    /// áudio canônico dentro dela (`microfone.wav`, `sistema.caf`, …).
    @discardableResult
    public func criarArquivoDeAudio(
        id: UUID,
        nome: String,
        _ fm: FileManager = .default
    ) throws -> URL {
        let pasta = try criarPastaDaGravacao(id: id, fm)
        return pasta.appendingPathComponent(nome)
    }

    /// URL absoluta de um arquivo importado dentro da pasta da gravação, com a extensão do arquivo de
    /// origem preservada — copiamos do jeito que veio, sem re-encodar (mesma escolha do Eko).
    @discardableResult
    public func criarArquivoImportado(
        id: UUID,
        extensao: String,
        _ fm: FileManager = .default
    ) throws -> URL {
        let pasta = try criarPastaDaGravacao(id: id, fm)
        return pasta.appendingPathComponent("\(Self.Nome.prefixoImportado).\(extensao)")
    }

    /// Só apague caminhos canônicos Gravacoes/<nome>, sem travessia. O nome pode ser o título da conversa,
    /// pois a pasta nem sempre conserva um UUID.
    public func removerGravacao(
        relativa: String,
        _ fm: FileManager = .default
    ) throws {
        let partes = relativa.split(separator: "/", omittingEmptySubsequences: false)
        guard partes.count == 2,
              partes[0] == Substring(Self.pastaGravacoes),
              !partes[1].isEmpty,
              partes[1] != ".",
              partes[1] != ".."
        else {
            throw ErroArmazenamento.caminhoDeGravacaoInvalido(relativa)
        }

        let pasta = resolver(relativo: relativa)
        guard fm.fileExists(atPath: pasta.path) else { return }
        try fm.removeItem(at: pasta)
    }

    /// Nomes canônicos dentro da pasta de uma gravação. O backend de áudio agora segue o Eko: sem mixagem
    /// prévia em disco. Os nomes antigos continuam aqui como leitura de gravações legadas.
    public enum Nome {
        /// WAV do microfone gravado pelo `AVAudioRecorder` — 16 kHz mono, 16 bits. É o canal "eu" e o
        /// insumo da transcrição.
        public static let microfone = "microfone.wav"
        /// CAF PCM do áudio do sistema no formato nativo do tap. É o canal "interlocutor".
        public static let sistema = "sistema.caf"
        /// Nome usado pela implementação anterior, mantido apenas para ler gravações já existentes.
        public static let sistemaM4ALegado = "sistema.m4a"
        /// Prefixo do arquivo importado: está sempre em `gravacao.<extensão>` porque só o nome canônico
        /// permite que a `Biblioteca` resolva o áudio guardando apenas a pasta relativa no modelo.
        public static let prefixoImportado = "gravacao"
        /// WAV canônico do áudio do sistema — nome legado (pré-Eko).
        public static let wavSistema = "sistema.wav"
        /// PCM canônico legado do microfone, mantido apenas para ler gravações feitas antes da migração
        /// para WAV.
        public static let pcmMicrofone = "microfone.pcm"
        /// PCM canônico legado do áudio do sistema.
        public static let pcmSistema = "sistema.pcm"
        /// Arquivamento legado: mixagem dos dois canais em AAC mono 16 kHz.
        public static let mixagem = "gravacao.m4a"
    }
}

public enum ErroArmazenamento: LocalizedError {
    case caminhoDeGravacaoInvalido(String)
    case caminhoRelativoInvalido(String)

    public var errorDescription: String? {
        switch self {
        case let .caminhoDeGravacaoInvalido(caminho):
            "O caminho da gravação não é seguro para excluir: \(caminho)"
        case let .caminhoRelativoInvalido(caminho):
            "O caminho guardado para esta conversa não aponta para uma pasta da biblioteca: \"\(caminho)\""
        }
    }
}
