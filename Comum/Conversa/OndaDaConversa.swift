import Accelerate
import Foundation
import PapagaioCore

/// A onda do áudio, de 0 a 1, guardada em `Caches/`: medir uma reunião de duas
/// horas leva segundos, e ela não muda.
enum OndaDaConversa {
    /// Mais que o player usa: ele junta o que não couber.
    static let quantidade = 200

    nonisolated static func picos(de fontes: [URL], conversa: ArquivoID) async -> [Float]? {
        await Task.detached(priority: .utility) {
            let guardada = arquivo(de: fontes, conversa: conversa)
            if let dados = try? Data(contentsOf: guardada), dados.count == quantidade {
                return dados.map { Float($0) / 255 }
            }
            guard let picos = await medir(fontes) else { return nil }
            try? FileManager.default.createDirectory(
                at: guardada.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try? Data(picos.map { UInt8(($0 * 255).rounded()) }).write(to: guardada, options: .atomic)
            return picos
        }.value
    }

    /// O tamanho das fontes entra no nome: áudio que muda não reaproveita a
    /// onda antiga.
    nonisolated static func arquivo(de fontes: [URL], conversa: ArquivoID) -> URL {
        let bytes = fontes.reduce(0) { total, url in
            total + ((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return URL.cachesDirectory
            .appending(path: "Ondas", directoryHint: .isDirectory)
            .appending(path: "\(conversa.rawValue.uuidString)-\(bytes).onda")
    }

    /// Dois canais: em cada instante vale quem falou mais alto.
    private nonisolated static func medir(_ fontes: [URL]) async -> [Float]? {
        var colunas: [Float]?
        for fonte in fontes {
            guard let medidas = try? await OndaDoAudio.picos(de: fonte, quantidade: quantidade) else { continue }
            colunas = colunas.map { vDSP.maximum($0, medidas) } ?? medidas
        }
        return colunas
    }
}
