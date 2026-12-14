import SwiftUI

/// Filtra a grade de mídias pela conversa.
struct CartaoFiltroDeConversaMidia: View {
    let conversa: MidiasDaConversaGeral
    let selecionado: Bool
    let acao: () -> Void

    private var tamanhoTotal: Int64 {
        conversa.anexos.reduce(0) { $0 + $1.tamanho }
    }

    var body: some View {
        CartaoFiltroDeConversa(
            id: conversa.arquivo.id,
            titulo: conversa.titulo,
            selecionado: selecionado,
            acao: acao
        ) {
            Label(
                "\(conversa.anexos.count) \(conversa.anexos.count == 1 ? "Arquivo".localized : "Arquivos".localized)",
                systemImage: "photo.on.rectangle"
            )
            .lineLimit(1)
            .minimumScaleFactor(0.82)
            .fixedSize(horizontal: true, vertical: false)
            Label(formatoDeBytes(tamanhoTotal), systemImage: "externaldrive")
                .lineLimit(1)
                .minimumScaleFactor(0.82)
                .fixedSize(horizontal: true, vertical: false)
        }
    }
}
