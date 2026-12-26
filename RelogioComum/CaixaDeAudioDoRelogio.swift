import Foundation

struct CaixaDeAudioDoRelogio: Sendable {
    struct Entrada: Sendable {
        let gravacao: GravacaoDoRelogio
        let audio: URL
    }

    let raiz: URL

    /// A chegada do áudio é o último passo. Uma pasta só com metadados ainda não está pronta para importar.
    func receber(_ origem: URL, gravacao: GravacaoDoRelogio) throws {
        guard gravacao.duracao.isFinite, gravacao.duracao >= 1,
              gravacao.marcas.allSatisfy({ $0.instante.isFinite && $0.instante >= 0 })
        else { throw CocoaError(.fileReadCorruptFile) }

        let pasta = pasta(gravacao.id)
        let destino = audio(gravacao)
        let arquivos = FileManager.default
        try arquivos.createDirectory(at: pasta, withIntermediateDirectories: true)
        guard !arquivos.fileExists(atPath: destino.path) else { return }
        let dados = try JSONEncoder().encode(gravacao)
        try dados.write(to: pasta.appending(path: "gravacao.json"), options: .atomic)
        try arquivos.moveItem(at: origem, to: destino)
    }

    func listar() -> [Entrada] {
        let pastas = (try? FileManager.default.contentsOfDirectory(atPath: raiz.path)) ?? []
        return pastas.compactMap { nome in
            guard let id = UUID(uuidString: nome),
                  let dados = try? Data(contentsOf: pasta(id).appending(path: "gravacao.json")),
                  let gravacao = try? JSONDecoder().decode(GravacaoDoRelogio.self, from: dados),
                  gravacao.id == id,
                  FileManager.default.fileExists(atPath: audio(gravacao).path)
            else { return nil }
            return Entrada(gravacao: gravacao, audio: audio(gravacao))
        }.sorted { $0.gravacao.criadaEm < $1.gravacao.criadaEm }
    }

    func retirar(_ id: UUID) throws {
        try FileManager.default.removeItem(at: pasta(id))
    }

    private func pasta(_ id: UUID) -> URL {
        raiz.appending(path: id.uuidString, directoryHint: .isDirectory)
    }

    private func audio(_ gravacao: GravacaoDoRelogio) -> URL {
        pasta(gravacao.id).appending(path: "audio.\(gravacao.formato.rawValue)")
    }
}
