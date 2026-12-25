import CoreTransferable
import Foundation
import PapagaioCore
import UniformTypeIdentifiers

/// A conversa pronta para sair do app. O texto só é montado quando alguém o
/// pede: uma reunião longa tem centenas de falas.
struct ConversaParaCompartilhar: Sendable {
    let conversa: Arquivo
    let titulo: String
    /// Nomes de "Quem é quem?".
    let nomes: [String: String]

    private func nome(_ voz: VozDaConversa) -> String { VozesIOS.nome(de: voz, em: nomes) }

    // MARK: - Texto corrido

    /// Para colar numa mensagem: sem marcação.
    func texto() -> String {
        let transcricao = TranscricaoIOS.montar(conversa.trechos, importada: conversa.importadoEm != nil)
        var partes = ["\(titulo)\n\(FormatadorDeTempoIOS.dataComHora(conversa.criadoEm)) · \(FormatadorDeTempoIOS.duracao(conversa.duracao))"]
        if let resumo = conversa.resumo {
            partes.append("RESUMO\n\(resumo.visaoGeral)")
            if !resumo.proximosPassos.isEmpty {
                partes.append("PRÓXIMOS PASSOS\n" + resumo.proximosPassos
                    .map { linha(de: $0, vozes: transcricao.vozes) }
                    .joined(separator: "\n"))
            }
        }
        if !conversa.notas.isEmpty {
            partes.append("NOTAS\n" + conversa.notas
                .map { "\(FormatadorDeTempoIOS.relogio($0.start)) \($0.textoVisivel)" }
                .joined(separator: "\n"))
        }
        if !transcricao.falas.isEmpty {
            partes.append("TRANSCRIÇÃO\n" + transcricao.falas.map { fala in
                let quem = fala.abreTurno ? fala.voz.map { "\(nome($0)) (\(FormatadorDeTempoIOS.relogio(fala.inicio))): " } : nil
                return (quem ?? "") + fala.texto
            }.joined(separator: "\n"))
        }
        return partes.joined(separator: "\n\n")
    }

    private func linha(de passo: ProximoPasso, vozes: [VozDaConversa]) -> String {
        guard let responsavel = ResponsavelIOS.nome(passo, vozes: vozes, nomes: nomes) else {
            return "- \(passo.descricao)"
        }
        return "- \(passo.descricao) (\(responsavel))"
    }

    // MARK: - Markdown

    /// O documento do Mac (`ExportacaoMarkdown`), com o que o iPhone sabe a
    /// mais: no Mac os próximos passos viram tarefas; aqui eles entram no texto.
    func markdown() -> String {
        let transcricao = TranscricaoIOS.montar(conversa.trechos, importada: conversa.importadoEm != nil)
        let porRotulo = Dictionary(uniqueKeysWithValues: transcricao.vozes.map { ($0.id, nome($0)) })

        var limpa = conversa
        limpa.titulo = titulo
        limpa.resumo = conversa.resumo.map { resumo in
            Resumo(
                titulo: titulo, visaoGeral: resumo.visaoGeral, temas: resumo.temas,
                citacoes: resumo.citacoes.map { citacao in
                    Citacao(
                        texto: citacao.texto, speaker: transcricao.voz(de: citacao).map(nome), start: citacao.start
                    )
                },
                proximosPassos: resumo.proximosPassos
            )
        }
        // Os motores são nomes internos, e o canal ("Eu") mentiria: o
        // microfone do iPhone ouve a sala toda.
        limpa.engineTranscricao = nil
        limpa.engineResumo = nil
        if !transcricao.vozes.contains(where: { !$0.renomeavel }) {
            limpa.trechos = conversa.trechos.map {
                Trecho(id: $0.id, start: $0.start, end: $0.end, texto: $0.texto, speaker: nil, palavras: $0.palavras)
            }
        }
        let documento = ExportacaoMarkdown.gerar(
            arquivo: limpa, opcoes: OpcoesDeExportacao(nomeDeVoz: { porRotulo[$0] ?? $0 })
        )
        guard let passos = conversa.resumo?.proximosPassos, !passos.isEmpty else { return documento }
        let secao = "\n## Próximos passos\n\n"
            + passos.map { linha(de: $0, vozes: transcricao.vozes) }.joined(separator: "\n") + "\n"
        let corte = ["\n## Notas\n", "\n## Transcrição\n"].lazy.compactMap { documento.range(of: $0)?.lowerBound }.first
        guard let corte else { return documento + secao }
        return documento[..<corte] + secao + documento[corte...]
    }

    /// Nome de arquivo com o título, sem o que o sistema de arquivos recusa.
    var nomeDoArquivo: String {
        let limpo = titulo
            .components(separatedBy: CharacterSet(charactersIn: "/\\:*?\"<>|").union(.newlines).union(.controlCharacters))
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: ".")))
        return limpo.isEmpty ? "Conversa" : String(limpo.prefix(80))
    }

    fileprivate func pastaTemporaria() throws -> URL {
        let pasta = URL.temporaryDirectory
            .appending(path: "Compartilhar", directoryHint: .isDirectory)
            .appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        return pasta
    }
}

struct TextoParaCompartilhar: Transferable {
    let conversa: ConversaParaCompartilhar

    static var transferRepresentation: some TransferRepresentation {
        ProxyRepresentation { $0.conversa.texto() }
    }
}

struct MarkdownParaCompartilhar: Transferable {
    let conversa: ConversaParaCompartilhar

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: UTType("net.daringfireball.markdown") ?? .plainText) { item in
            SentTransferredFile(try item.arquivo())
        }
    }

    func arquivo() throws -> URL {
        let url = try conversa.pastaTemporaria().appending(path: "\(conversa.nomeDoArquivo).md")
        try conversa.markdown().write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}

/// Um M4A só, com os dois lados de uma chamada misturados. O WAV original
/// passa de 100 MB por hora e não cabe em mensagem nenhuma.
struct AudioParaCompartilhar: Transferable {
    let conversa: ConversaParaCompartilhar
    let fontes: [URL]

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .mpeg4Audio) { item in
            SentTransferredFile(try await item.arquivo())
        }
    }

    func arquivo() async throws -> URL {
        let url = try conversa.pastaTemporaria().appending(path: "\(conversa.nomeDoArquivo).m4a")
        try await CompactadorDeAudio.compactar(fontes, em: url)
        return url
    }
}
