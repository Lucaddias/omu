import SwiftUI

/// Enquanto não há nenhuma conversa, a janela diz por onde começar.
struct BoasVindasDaBiblioteca: View {
    let podeGravar: Bool
    let aoGravar: () -> Void
    let aoImportar: () -> Void

    var body: some View {
        EstadoVazio(
            titulo: "Grave sua primeira conversa".localized,
            mensagem: "O Ōmu ouve o microfone e o som do Mac, escreve quem disse o quê e guarda tudo aqui.".localized,
            simbolo: "waveform"
        ) {
            HStack(spacing: OmuTema.Espaco.curto) {
                Button("Gravar agora".localized, action: aoGravar)
                    .buttonStyle(.omuPrincipal)
                    .disabled(!podeGravar)
                Button("Importar um áudio".localized, action: aoImportar)
                    .buttonStyle(.omuSecundario)
            }
            .fixedSize()
        }
    }
}
