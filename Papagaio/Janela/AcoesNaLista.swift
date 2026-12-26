import PapagaioCore
import SwiftUI

/// O que dá para fazer com as conversas marcadas, no menu do botão direito e nos menus da conversa aberta.
@MainActor
struct AcoesNaLista {
    let loja: LojaDoMac
    let pastas: PastasDoMac
    let exportacao: ExportacaoDaConversa
    let aoRenomear: (ArquivoID) -> Void
    let aoAbrirFicha: (Arquivo) -> Void
    /// Cria uma pasta e já leva as conversas para ela.
    let aoCriarPasta: (Set<ArquivoID>) -> Void
    let aoAbrirAjustes: () -> Void

    private var biblioteca: Biblioteca { loja.biblioteca }

    func apagar(_ ids: Set<ArquivoID>) { loja.apagar(Array(ids)) }

    func compartilhar(_ arquivo: Arquivo, jaCompleto: Bool = false) {
        exportacao.compartilhar(arquivo, audio: biblioteca.audio(de: arquivo), biblioteca: jaCompleto ? nil : biblioteca)
    }

    private func salvar(_ arquivo: Arquivo, jaCompleto: Bool = false) {
        exportacao.salvar(
            arquivo, audio: biblioteca.audio(de: arquivo), titulo: loja.cartao(de: arquivo).titulo,
            biblioteca: jaCompleto ? nil : biblioteca
        )
    }

    func agir(_ acao: SituacaoDaConversa.Acao, em id: ArquivoID) {
        switch acao {
        case .transcrever: loja.transcrever(id)
        case .resumir: loja.resumir(id)
        case .abrirAjustesDoIOS, .escolherTranscricao, .baixarModelo: aoAbrirAjustes()
        }
    }

    @ViewBuilder
    func menu(para ids: Set<ArquivoID>, completa: Arquivo? = nil) -> some View {
        if ids.count == 1, let id = ids.first, let arquivo = biblioteca.arquivo(id: id.rawValue) {
            let paraExportar = completa?.id == id ? completa! : arquivo
            let jaCompleto = completa?.id == id
            Button("Renomear…".localized, systemImage: "pencil") { aoRenomear(id) }
            Button("Ficha da conversa…".localized, systemImage: "person.text.rectangle") { aoAbrirFicha(arquivo) }
            Divider()
            organizar(ids)
            Divider()
            Button("Compartilhar…".localized, systemImage: "square.and.arrow.up") {
                compartilhar(paraExportar, jaCompleto: jaCompleto)
            }
            Button("Salvar em…".localized, systemImage: "arrow.down.circle") {
                salvar(paraExportar, jaCompleto: jaCompleto)
            }
            Button("Duplicar".localized, systemImage: "plus.square.on.square") { duplicar(arquivo) }
                .disabled(biblioteca.estado(de: arquivo).ocupado)
            Divider()
            processar(arquivo)
            Divider()
        } else if !ids.isEmpty {
            organizar(ids)
            Divider()
        }
        if !ids.isEmpty {
            Button(
                ids.count == 1 ? "Apagar".localized : "Apagar %d conversas".localized(ids.count),
                systemImage: "trash", role: .destructive
            ) { apagar(ids) }
        }
    }

    @ViewBuilder
    func organizar(_ ids: Set<ArquivoID>) -> some View {
        let todas = ids.allSatisfy(pastas.favorita)
        Button(
            todas ? "Tirar das favoritas".localized : "Marcar como favorita".localized,
            systemImage: todas ? "star.slash" : "star"
        ) { pastas.favoritar(Array(ids), !todas) }
        Menu("Mover para".localized, systemImage: "folder") {
            ForEach(pastas.nomes, id: \.self) { nome in
                Button(nome) { pastas.mover(Array(ids), para: nome) }
                    .disabled(ids.allSatisfy { pastas.pasta(de: $0) == nome })
            }
            if !pastas.nomes.isEmpty { Divider() }
            Button("Nova pasta…".localized) { aoCriarPasta(ids) }
            if ids.contains(where: { pastas.pasta(de: $0) != nil }) {
                Button("Tirar da pasta".localized) { pastas.mover(Array(ids), para: nil) }
            }
        }
    }

    @ViewBuilder
    private func processar(_ arquivo: Arquivo) -> some View {
        let ocupada = biblioteca.estado(de: arquivo).ocupado
        if arquivo.trechos.isEmpty {
            Button("Transcrever".localized, systemImage: "text.badge.plus") { loja.transcrever(arquivo.id) }
                .disabled(ocupada || arquivo.semAudio)
        } else {
            Button("Refazer o resumo".localized, systemImage: "sparkles") { loja.resumir(arquivo.id) }
                .disabled(ocupada)
            Button("Transcrever de novo…".localized, systemImage: "arrow.clockwise") { loja.transcrever(arquivo.id) }
                .disabled(ocupada || arquivo.semAudio)
            Button("Separar as vozes".localized, systemImage: "person.2.wave.2") {
                Task { await biblioteca.diarizarTranscricao(arquivo) }
            }
            // Quem diz de quem é cada palavra é o tempo dela.
            .disabled(ocupada || arquivo.semAudio || arquivo.possuiPalavrasComTimestamp == false)
        }
    }

    private func duplicar(_ arquivo: Arquivo) {
        Task {
            guard let copia = await biblioteca.duplicar(arquivo) else { return }
            PreferenciasVisuaisDoArquivo.copiar(de: arquivo.id, para: copia.id)
            pastas.reler()
        }
    }
}
