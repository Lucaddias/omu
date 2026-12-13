import CryptoKit
import Foundation

/// Descrição de um peso de modelo que o app precisa ter em disco.
public struct PesoDeModelo: Sendable, Hashable {
    public let nomeArquivo: String
    public let bytes: Int64
    public let sha256: String
    public let url: URL

    public init(nomeArquivo: String, bytes: Int64, sha256: String, url: URL) {
        self.nomeArquivo = nomeArquivo
        self.bytes = bytes
        self.sha256 = sha256
        self.url = url
    }
}

/// Whisper selecionado para transcrição e Qwen3.5 9B
/// Q4_K_M (6,2 GB) para resumo local.
///
/// As URLs apontam para um commit do repositório, não para `main`: o SHA-256
/// é fixo, e um arquivo trocado no ramo faria toda instalação nova falhar no
/// checksum.
public enum Pesos {
    public static let whisperLargeV3TurboQ5 = PesoDeModelo(
        nomeArquivo: "ggml-large-v3-turbo-q5_0.bin",
        bytes: 574_041_195,
        sha256: "394221709cd5ad1f40c46e6031ca61bce88931e6e088c188294c6d5a55ffa7e2",
        url: URL(string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-large-v3-turbo-q5_0.bin")!
    )

    public static var whisper: PesoDeModelo { ModeloWhisper.escolhido().peso }
    public static let nomesObsoletosDeWhisper: [String] = ["ggml-large-v3.bin"]

    public static let qwen35_9B = PesoDeModelo(
        nomeArquivo: "Qwen_Qwen3.5-9B-Q4_K_M.gguf",
        bytes: 6_169_341_984,
        sha256: "d784ce9eda1a5a7b51e8f705a9e6310844bf4f173654d115823c775fdea56d43",
        url: URL(string: "https://huggingface.co/bartowski/Qwen_Qwen3.5-9B-GGUF/resolve/182be2fd6c7bc44887d88a91cb03ff009cc9f549/Qwen_Qwen3.5-9B-Q4_K_M.gguf")!
    )

    public static var todos: [PesoDeModelo] { [whisper, qwen35_9B] }

    /// O que precisa estar em disco para o modo de resumo escolhido. Na nuvem
    /// privada o Qwen não é usado: só o Whisper é exigido — e baixado.
    public static func necessarios(para modo: ModoDeResumo) -> [PesoDeModelo] {
        switch modo {
        case .local: todos
        case .nuvemPrivada: [whisper]
        }
    }
}

/// Resultado do preflight de hardware, na ordem exata do Passo 3.
public enum ResultadoPreflight: Sendable, Equatable {
    /// Tudo pronto: hardware passa e os dois pesos estão íntegros.
    case pronto

    /// `bloqueia` — não existe caminho degradado.
    case ramInsuficiente(instalada: Int64, minima: Int64)
    case discoInsuficiente(livre: Int64, minimo: Int64)

    /// Hardware passa, mas falta baixar (ou rebaixar) peso.
    case pesosFaltando([PesoDeModelo])

    /// Passa, com ressalva: o usuário decide se adia.
    case termicoCritico

    public var bloqueia: Bool {
        switch self {
        case .ramInsuficiente, .discoInsuficiente: true
        case .pronto, .pesosFaltando, .termicoCritico: false
        }
    }

    public var mensagem: String {
        switch self {
        case .pronto:
            "Tudo pronto."
        case let .ramInsuficiente(instalada, minima):
            Self.mensagemDeRAM(instalada: instalada, minima: minima)
        case let .discoInsuficiente(livre, minimo):
            "São necessários \(Preflight.gb(minimo)) livres neste Mac, e há "
                + "\(Preflight.gb(livre)) disponíveis."
        case let .pesosFaltando(pesos):
            "Faltam baixar \(pesos.count) modelo(s): "
                + pesos.map(\.nomeArquivo).joined(separator: ", ")
        case .termicoCritico:
            "Seu Mac está muito quente. Transcrever agora vai ficar lento e esquentar mais. "
                + "Dá para adiar."
        }
    }
}

extension ResultadoPreflight {
    /// Três situações diferentes cabem em "memória insuficiente": o Mac não
    /// transcreve nem com o resumo na nuvem; o Mac não carrega o Qwen mas a
    /// nuvem privada resolve; ou não há alternativa nenhuma.
    static func mensagemDeRAM(
        instalada: Int64,
        minima: Int64,
        nuvemDisponivel: Bool = NuvemPrivada.disponibilidade == .disponivel
    ) -> String {
        if minima < Preflight.ramMinima {
            return "O Ōmu precisa de \(Preflight.gb(minima)) de memória para transcrever e este Mac tem "
                + "\(Preflight.gb(instalada)). A transcrição roda inteiramente no seu Mac, e o modelo não cabe."
        }
        if nuvemDisponivel, instalada >= Preflight.ramMinimaNaNuvem {
            return "O resumo neste Mac precisa de \(Preflight.gb(minima)) de memória e este Mac tem "
                + "\(Preflight.gb(instalada)). Escolha o resumo pela nuvem privada da Apple em "
                + "Configurações: a transcrição continua no seu Mac e o modelo do resumo não precisa caber aqui."
        }
        return "O Ōmu precisa de \(Preflight.gb(minima)) de memória e este Mac tem "
            + "\(Preflight.gb(instalada)). Não há modo reduzido: a transcrição e o resumo "
            + "rodam inteiramente no seu Mac, e os modelos não cabem."
    }
}

/// Preflight de hardware e de pesos.
///
/// A ordem é a do Passo 3 e importa: não faz sentido oferecer download de modelos
/// para um Mac que nunca vai conseguir carregar os modelos.
public struct Preflight: Sendable {
    /// Mantido conservadoramente durante a avaliação do Qwen3.5: só uma
    /// medição real pode autorizar reduzir o mínimo de hardware.
    public static let ramMinima: Int64 = 18 * 1_073_741_824
    /// Com o resumo na nuvem privada só o Whisper fica residente: o piso
    /// passa a ser o do menor Mac com Apple Intelligence.
    ///
    /// Em 2026-12-10, `papagaio-eval transcrever` num Mac M5 de 24 GiB,
    /// com whisper.cpp v1.9.1, Metal e Flash Attention, mediu carga de
    /// 0,19–0,39 s em processos novos com cache do Metal aquecido.
    /// Em três clipes em português de 4,26–14,33 s, a velocidade com carga
    /// foi de 3,11–11,74× o tempo real. Os picos foram 802 MB de
    /// `phys_footprint` e 809 MB de RSS (medidos com `/usr/bin/time -l`).
    /// A primeira inicialização do Metal levou 6,86 s em uma execução
    /// anterior. O piso continua sendo o dos Macs com Apple Intelligence.
    #if os(iOS)
    public static let ramMinimaNaNuvem: Int64 = 4 * 1_073_741_824
    #else
    public static let ramMinimaNaNuvem: Int64 = 8 * 1_073_741_824
    #endif

    public static func ramMinima(para modo: ModoDeResumo) -> Int64 {
        switch modo {
        case .local: ramMinima
        case .nuvemPrivada: ramMinimaNaNuvem
        }
    }
    /// Referência histórica. O preflight usa os pesos faltantes (574 MB do
    /// Whisper e 6,2 GB do Qwen no modo local) mais a folga.
    public static let discoMinimo: Int64 = 20 * 1_073_741_824
    /// Espaço para o trabalho em si (áudio decodificado, banco, temporários)
    /// e para o sistema não ficar no limite durante um download.
    public static let folgaDeDisco: Int64 = 2 * 1_073_741_824

    private let pastaDeModelos: URL
    /// Injetável nos testes; em produção é o disco de verdade.
    private let discoLivreInjetado: Int64?

    public init(pastaDeModelos: URL, discoLivre: Int64? = nil) {
        self.pastaDeModelos = pastaDeModelos
        self.discoLivreInjetado = discoLivre
    }

    /// Quanto precisa estar livre para baixar o que falta: os bytes dos pesos
    /// ausentes mais a folga. Com tudo instalado, só a folga.
    public static func discoNecessario(paraBaixar faltando: [PesoDeModelo]) -> Int64 {
        faltando.reduce(folgaDeDisco) { $0 + $1.bytes }
    }

    /// O preflight do modo de resumo escolhido: na nuvem privada, só o
    /// Whisper e o piso de memória dele.
    public func avaliar(
        para modo: ModoDeResumo,
        verificarChecksum: Bool = false
    ) -> ResultadoPreflight {
        avaliar(
            pesos: Pesos.necessarios(para: modo),
            ramMinima: Self.ramMinima(para: modo),
            verificarChecksum: verificarChecksum
        )
    }

    /// Roda os quatro portões na ordem, parando no primeiro que bloqueia.
    public func avaliar(
        pesos: [PesoDeModelo] = Pesos.todos,
        verificarChecksum: Bool = false
    ) -> ResultadoPreflight {
        avaliar(pesos: pesos, ramMinima: Self.ramMinima, verificarChecksum: verificarChecksum)
    }

    public func avaliar(
        pesos: [PesoDeModelo] = Pesos.todos,
        ramMinima: Int64,
        verificarChecksum: Bool = false
    ) -> ResultadoPreflight {
        // 1. RAM física — bloqueia.
        let ram = Self.ramInstalada
        guard ram >= ramMinima else {
            return .ramInsuficiente(instalada: ram, minima: ramMinima)
        }

        // 2. Pesos presentes e íntegros.
        let faltando = pesos.filter { !pesoValido($0, verificarChecksum: verificarChecksum) }

        // 3. Disco livre — exige espaço para os pesos ausentes e a folga.
        let livre = discoLivre
        let necessario = Self.discoNecessario(paraBaixar: faltando)
        guard livre >= necessario else {
            return .discoInsuficiente(livre: livre, minimo: necessario)
        }

        // 4. Faltando peso — oferece download.
        guard faltando.isEmpty else { return .pesosFaltando(faltando) }

        // 5. Térmico — avisa.
        if ProcessInfo.processInfo.thermalState == .critical {
            return .termicoCritico
        }

        return .pronto
    }

    /// Um peso é válido se existe, tem o tamanho esperado e — quando pedido —
    /// bate o SHA-256. Checar os pesos em streaming não é de graça: só na instalação e
    /// quando o usuário pedir verificação, não a cada abertura.
    public func pesoValido(_ peso: PesoDeModelo, verificarChecksum: Bool) -> Bool {
        let caminho = pastaDeModelos.appendingPathComponent(peso.nomeArquivo)
        guard let atributos = try? FileManager.default.attributesOfItem(atPath: caminho.path),
              let tamanho = atributos[.size] as? Int64,
              tamanho == peso.bytes
        else { return false }

        guard verificarChecksum, !peso.sha256.isEmpty else { return true }
        guard let hash = try? Self.sha256(de: caminho) else { return false }
        return hash == peso.sha256
    }

    // MARK: - Medições

    public static var ramInstalada: Int64 {
        Int64(ProcessInfo.processInfo.physicalMemory)
    }

    public var discoLivre: Int64 {
        if let discoLivreInjetado { return discoLivreInjetado }
        let valores = try? pastaDeModelos.resourceValues(
            forKeys: [.volumeAvailableCapacityForImportantUsageKey]
        )
        if let importante = valores?.volumeAvailableCapacityForImportantUsage {
            return Int64(importante)
        }
        // Fallback: a pasta pode ainda não existir.
        let raiz = URL(fileURLWithPath: NSHomeDirectory())
        let deRaiz = try? raiz.resourceValues(
            forKeys: [.volumeAvailableCapacityForImportantUsageKey]
        )
        return Int64(deRaiz?.volumeAvailableCapacityForImportantUsage ?? 0)
    }

    /// SHA-256 em streaming: um `Data(contentsOf:)` de vários GB estoura a memória
    /// justamente na máquina que já está no limite.
    public static func sha256(de url: URL) throws -> String {
        let arquivo = try FileHandle(forReadingFrom: url)
        defer { try? arquivo.close() }

        var digestor = SHA256()
        while true {
            let bloco = try autoreleasepool {
                try arquivo.read(upToCount: 4 * 1_048_576)
            }
            guard let bloco, !bloco.isEmpty else { break }
            digestor.update(data: bloco)
        }
        return digestor.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func gb(_ bytes: Int64) -> String {
        String(format: "%.0f GB", Double(bytes) / 1_073_741_824)
    }
}
