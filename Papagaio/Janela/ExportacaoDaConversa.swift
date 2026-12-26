import AppKit
import PapagaioCore

/// Mandar uma conversa ou uma pasta inteira para alguém, ou ficar com uma cópia: documento e áudio num pacote só.
@MainActor
final class ExportacaoDaConversa {
    /// O painel do sistema não segura quem responde por ele.
    private var opcoes: OpcoesDeCompartilhamento?

    static func completo(_ arquivo: Arquivo, de biblioteca: Biblioteca?) async -> Arquivo {
        var completo = if let biblioteca {
            (try? await biblioteca.buscarArquivoCompleto(id: arquivo.id.rawValue)) ?? arquivo
        } else {
            arquivo
        }
        completo.trechos = CorrecaoDaFala.comVozes(completo.trechos) {
            FalantePreservadoParaTrecho.obter(para: $0, arquivo: completo.id)
        }
        return completo
    }

    func compartilhar(_ arquivo: Arquivo, audio: URL, biblioteca: Biblioteca? = nil) {
        Task {
            let completo = await Self.completo(arquivo, de: biblioteca)
            mostrarPainel(com: await Self.pacote(de: completo, audio: audio))
        }
    }

    func compartilhar(pasta nome: String, de biblioteca: Biblioteca) {
        Task {
            do {
                let pacote = try await PastasDaBiblioteca.pacote(nome, biblioteca: biblioteca)
                defer { DossieDaConversa.descartarPastaTemporaria(pacote) }
                mostrarPainel(com: [try await Task.detached { try DossieDaConversa.zipar(pacote) }.value])
            } catch {
                Self.avisar(error)
            }
        }
    }

    private func mostrarPainel(com itens: [Any]) {
        let arquivos = itens.compactMap { $0 as? URL }
        let painel = NSSharingServicePicker(items: itens)
        let opcoes = OpcoesDeCompartilhamento(arquivos: arquivos)
        self.opcoes = opcoes
        painel.delegate = opcoes
        guard let view = NSApp.keyWindow?.contentView else {
            arquivos.forEach(DossieDaConversa.descartarArquivoTemporario)
            return
        }
        let ponteiro = view.convert(view.window?.mouseLocationOutsideOfEventStream ?? .zero, from: nil)
        painel.show(relativeTo: CGRect(origin: ponteiro, size: CGSize(width: 1, height: 1)), of: view, preferredEdge: .minY)
    }

    /// Sem o áudio, ainda dá para mandar o texto.
    private static func pacote(de arquivo: Arquivo, audio: URL) async -> [Any] {
        if let pacote = try? await Task.detached(operation: {
            try DossieDaConversa.pacoteComAudio(arquivo: arquivo, audioPrincipal: audio)
        }).value { return [pacote] }
        if let documento = try? DossieDaConversa.markdownTemporario(arquivo: arquivo) { return [documento] }
        return [DossieDaConversa.gerar(arquivo: arquivo)]
    }

    // O destino vem primeiro: montar o pacote antes seria trabalho jogado fora num "Cancelar".

    func salvar(_ arquivo: Arquivo, audio: URL, titulo: String, biblioteca: Biblioteca? = nil) {
        guard let destino = Self.escolherDestino(de: titulo) else { return }
        Task {
            let completo = await Self.completo(arquivo, de: biblioteca)
            do {
                try await Task.detached {
                    let pacote = try DossieDaConversa.pacoteComAudio(arquivo: completo, audioPrincipal: audio)
                    defer { DossieDaConversa.descartarArquivoTemporario(pacote) }
                    try Self.copiar(pacote, para: destino)
                }.value
            } catch {
                Self.avisar(error)
            }
        }
    }

    func salvar(pasta nome: String, de biblioteca: Biblioteca) {
        guard let destino = Self.escolherDestino(de: nome) else { return }
        Task {
            do {
                let pacote = try await PastasDaBiblioteca.pacote(nome, biblioteca: biblioteca)
                try await Task.detached {
                    defer { DossieDaConversa.descartarPastaTemporaria(pacote) }
                    try Self.copiar(pacote, para: destino)
                }.value
            } catch {
                Self.avisar(error)
            }
        }
    }

    private static func escolherDestino(de titulo: String) -> URL? {
        let painel = NSOpenPanel()
        painel.title = "Escolha onde salvar %@".localized(titulo)
        painel.prompt = "Salvar aqui".localized
        painel.canChooseFiles = false
        painel.canChooseDirectories = true
        painel.canCreateDirectories = true
        return painel.runModal() == .OK ? painel.url : nil
    }

    private nonisolated static func copiar(_ pacote: URL, para destino: URL) throws {
        let acesso = destino.startAccessingSecurityScopedResource()
        defer { if acesso { destino.stopAccessingSecurityScopedResource() } }
        try CopiaSegura.copiar(pacote, substituindo: destino.appendingPathComponent(pacote.lastPathComponent))
    }

    private static func avisar(_ erro: any Error) {
        let alerta = NSAlert()
        alerta.messageText = "Não foi possível salvar".localized
        alerta.informativeText = erro.localizedDescription
        alerta.alertStyle = .warning
        alerta.runModal()
    }
}
