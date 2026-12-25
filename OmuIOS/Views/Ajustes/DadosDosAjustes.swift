import Foundation
import PapagaioCore

enum ContaDosAjustes: Equatable {
    case desligada, consultando, conectada, semConta, restrita, indisponivel

    var titulo: String {
        switch self {
        case .desligada: "Desligado"
        case .consultando: "Verificando…"
        case .conectada: "Conta conectada"
        case .semConta: "Sem conta"
        case .restrita: "Conta restrita"
        case .indisponivel: "Indisponível"
        }
    }

    var explicacao: String {
        switch self {
        case .desligada: "A sincronização com o iCloud está desligada neste iPhone."
        case .consultando: "Verificando a conta do iCloud deste iPhone."
        case .conectada: "A biblioteca pessoal sincroniza em segundo plano entre aparelhos com a mesma Conta Apple."
        case .semConta: "Entre na sua Conta Apple nos Ajustes do iPhone para sincronizar a biblioteca."
        case .restrita: "Este iPhone tem uma restrição de acesso ao iCloud. Confira a Conta Apple nos Ajustes."
        case .indisponivel: "Não foi possível verificar a conta. Confira a conexão e tente novamente."
        }
    }
}

struct EspacoDosAjustes: Sendable, Equatable {
    let audios: Int64
    let whisper: Int64
    var total: Int64 { audios + whisper }

    static func medir(raiz: URL) async -> Self {
        let tarefa = Task.detached(priority: .utility) { medirNoDisco(raiz: raiz) }
        return await withTaskCancellationHandler {
            await tarefa.value
        } onCancel: {
            tarefa.cancel()
        }
    }

    nonisolated private static func medirNoDisco(raiz: URL) -> Self {
        let armazenamento = Armazenamento(raiz: raiz)
        let nomes = Set(ModeloWhisper.allCases.flatMap {
            [$0.peso.nomeArquivo, $0.peso.nomeArquivo + ".parcial"]
        })
        let pastaDeGravacoes = raiz.appendingPathComponent(Armazenamento.pastaGravacoes, isDirectory: true)
        let chaves: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey]
        func somar(em pasta: URL, incluir: (URL) -> Bool) -> Int64 {
            guard let arquivos = FileManager.default.enumerator(
                at: pasta, includingPropertiesForKeys: Array(chaves), options: [.skipsHiddenFiles]
            ) else { return 0 }
            var total: Int64 = 0
            for case let arquivo as URL in arquivos {
                if Task.isCancelled { break }
                guard incluir(arquivo), let dados = try? arquivo.resourceValues(forKeys: chaves),
                      dados.isRegularFile == true else { continue }
                total += Int64(dados.fileSize ?? 0)
            }
            return total
        }

        let canais = Set([
            Armazenamento.Nome.microfone, Armazenamento.Nome.sistema, Armazenamento.Nome.sistemaM4ALegado,
            Armazenamento.Nome.wavSistema, Armazenamento.Nome.pcmMicrofone, Armazenamento.Nome.pcmSistema
        ])
        let audios = somar(em: pastaDeGravacoes) { arquivo in
            canais.contains(arquivo.lastPathComponent)
                || arquivo.deletingPathExtension().lastPathComponent == Armazenamento.Nome.prefixoImportado
        }
        return Self(audios: audios, whisper: somar(em: armazenamento.pastaDeModelos) {
            nomes.contains($0.lastPathComponent)
        })
    }

    static func formatar(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

enum DadosDosAjustes {
    static var versao: String {
        let versao = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let compilacao = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        if let versao, let compilacao { return "\(versao) (\(compilacao))" }
        return versao ?? compilacao ?? "Indisponível"
    }

    static func cota(_ cota: CotaDaNuvemPrivada) -> String {
        if cota.limiteAtingido { return "Limite atingido" }
        if cota.proximaDoLimite { return "Perto do limite" }
        return "Dentro do limite"
    }

    static func erroDeDownload(_ detalhe: String) -> String {
        if detalhe.hasPrefix("São necessários") || detalhe.hasPrefix("O Ōmu precisa") { return detalhe }
        return "Não foi possível baixar o Whisper. Suas conversas continuam salvas."
    }

    static func diasRestantes(_ dias: Int) -> String {
        if dias <= 0 { return "Será apagada em breve" }
        return dias == 1 ? "Resta 1 dia" : "Restam \(dias) dias"
    }
}
