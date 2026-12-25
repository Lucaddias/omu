import PapagaioCore
import SwiftUI

/// Os botões da barra de navegação: compartilhar e o resto.
struct AcoesDaConversa: ToolbarContent {
    let modelo: ModeloDoDetalhe
    /// Em janela baixa a lupa não cabe junto das seções.
    let comLupa: Bool

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            if comLupa { BotaoDaLupa(modelo: modelo) }
            BotaoDeCompartilhar(modelo: modelo)
            MenuDaConversa(modelo: modelo)
        }
    }
}

private struct BotaoDeCompartilhar: View {
    let modelo: ModeloDoDetalhe

    var body: some View {
        if let conversa = modelo.conversaComNotas {
            let pronta = ConversaParaCompartilhar(conversa: conversa, titulo: modelo.titulo, nomes: modelo.vozes.nomes)
            let fontes = modelo.escuta.audio == .pronto ? modelo.store.biblioteca.fontesDeAudio(conversa) : []
            Menu {
                if conversa.resumo != nil || !conversa.trechos.isEmpty || !conversa.notas.isEmpty {
                    ShareLink(
                        item: TextoParaCompartilhar(conversa: pronta), subject: Text(modelo.titulo),
                        preview: SharePreview(modelo.titulo)
                    ) { Label("Texto", systemImage: "text.alignleft") }
                    ShareLink(
                        item: MarkdownParaCompartilhar(conversa: pronta), subject: Text(modelo.titulo),
                        preview: SharePreview("\(modelo.titulo).md")
                    ) { Label("Documento Markdown", systemImage: "doc.text") }
                }
                if !fontes.isEmpty {
                    ShareLink(
                        item: AudioParaCompartilhar(conversa: pronta, fontes: fontes), subject: Text(modelo.titulo),
                        preview: SharePreview("\(modelo.titulo).m4a")
                    ) { Label("Áudio", systemImage: "waveform") }
                }
            } label: {
                Label("Compartilhar", systemImage: "square.and.arrow.up")
            }
        }
    }
}

private struct MenuDaConversa: View {
    let modelo: ModeloDoDetalhe

    @Environment(\.dismiss) private var voltar
    @State private var renomeando = false
    @State private var movendo = false
    @State private var nomeando = false
    @State private var confirmandoTranscricao = false

    private var temTranscricao: Bool { !modelo.transcricao.falas.isEmpty }
    private var podeTranscreverDeNovo: Bool {
        modelo.podeEditar && modelo.escuta.audio == .pronto && !modelo.situacao.estaTrabalhando
            && modelo.situacao != .esperando
    }

    var body: some View {
        Menu {
            if modelo.podeEditar {
                Section {
                    Button("Renomear", systemImage: "pencil") { renomeando = true }
                    Button("Mover para pasta…", systemImage: "folder") { movendo = true }
                    if modelo.transcricao.vozes.contains(where: \.renomeavel) {
                        Button("Quem é quem?", systemImage: "person.2") { nomeando = true }
                    }
                }
            }
            Section {
                if temTranscricao {
                    Button(
                        modelo.leitura.lendo ? "Parar de ler" : "Ler em voz alta",
                        systemImage: modelo.leitura.lendo ? "stop.fill" : "speaker.wave.2",
                        action: modelo.alternarLeitura
                    )
                }
                if podeTranscreverDeNovo {
                    Button("Transcrever de novo", systemImage: "arrow.clockwise") {
                        if modelo.conversa?.resumo == nil { transcrever() } else { confirmandoTranscricao = true }
                    }
                }
            }
            if modelo.podeEditar {
                Section {
                    Button("Apagar", systemImage: "trash", role: .destructive, action: apagar)
                }
            }
        } label: {
            Label("Mais ações", systemImage: "ellipsis")
        }
        .confirmationDialog(
            "Transcrever “\(modelo.titulo)” de novo?", isPresented: $confirmandoTranscricao, titleVisibility: .visible
        ) {
            Button("Transcrever de novo", role: .destructive, action: transcrever)
        } message: {
            Text("O resumo atual sai junto, porque descreve a transcrição antiga. O áudio e as notas ficam.")
        }
        .renomearConversa(modelo, aberto: $renomeando)
        .sheet(isPresented: $movendo) { SeletorDePastaIOS(store: modelo.store, arquivoID: modelo.id) }
        .sheet(isPresented: $nomeando) { QuemEQuemIOS(modelo: modelo) }
    }

    private func transcrever() {
        modelo.store.processador.transcrever(modelo.id)
    }

    private func apagar() {
        let (store, id) = (modelo.store, modelo.id)
        voltar()
        Task { await store.biblioteca.apagar(id) }
    }
}
