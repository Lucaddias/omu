import Foundation

/// As mensagens que chegaram e ainda não foram lidas. Ficam em disco: o sistema as entrega com o app fechado.
struct CorreioDoRelogio: Sendable {
    let raiz: URL

    func receber(_ mensagem: MensagemDoRelogio) throws {
        try FileManager.default.createDirectory(at: raiz, withIntermediateDirectories: true)
        let micros = Int64((Date().timeIntervalSince1970 * 1_000_000).rounded())
        let nome = String(format: "%016lld-%@", max(0, micros), UUID().uuidString)
        let url = raiz.appending(path: nome).appendingPathExtension("json")
        try JSONEncoder().encode(mensagem).write(to: url, options: .atomic)
    }

    /// Todas, na ordem em que chegaram, já fora da caixa. A que não se entende sai junto: presa ali, ela seguraria as
    /// outras para sempre. Perder uma não custa nada, porque o relógio pergunta de novo.
    func retirar() -> [MensagemDoRelogio] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: raiz, includingPropertiesForKeys: nil)) ?? []
        return urls.filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .compactMap { url in
                defer { try? FileManager.default.removeItem(at: url) }
                return (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(MensagemDoRelogio.self, from: $0) }
            }
    }
}
