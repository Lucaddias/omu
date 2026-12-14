import SwiftUI

struct CartaoDeAnexoDeMidia: View {
    let anexo: AnexoDeMidiaDaConversa
    let aoAbrir: () -> Void
    let aoRemover: () -> Void
    /// A grade agregada mostra a conversa de origem. No detalhe, o título da página já a identifica.
    var origem: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: PapagaioTema.Espaco.largo) {
            Button(action: aoAbrir) {
                VStack(alignment: .leading, spacing: PapagaioTema.Espaco.medio) {
                    PreviaDoAnexoDeMidia(anexo: anexo)
                        .frame(maxWidth: .infinity)

                    // `minHeight` aqui é só o piso de duas linhas; o cartão em volta não tem mais
                    // `maxHeight`, então um nome maior estica o cartão em vez de ser cortado.
                    Text(anexo.nome)
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(PapagaioTema.texto)
                        .frame(minHeight: 44, alignment: .topLeading)

                    if let origem {
                        Text(origem)
                            .font(.callout)
                            .foregroundStyle(PapagaioTema.textoSecundario)
                            .lineLimit(1)
                    .minimumScaleFactor(0.82)
                            .truncationMode(.tail)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .buttonStyle(.plain)
            .help("Mostrar %@ no Finder".localized(anexo.nome))

            // Mantenha os selos fora do botão para que a dica de abrir no Finder não cubra os metadados.
            HStack(spacing: PapagaioTema.Espaco.minimo) {
                SeloDeMidia(texto: anexo.tipoVisual.localized, simbolo: anexo.simbolo)
                SeloDeMidia(texto: anexo.extensaoVisual, simbolo: "doc.text")
                SeloDeMidia(texto: formatoDeBytes(anexo.tamanho), simbolo: "externaldrive")
            }
            .lineLimit(1)
            .minimumScaleFactor(0.82)
            .frame(maxWidth: .infinity, minHeight: 38, alignment: .topLeading)

            Spacer(minLength: 0)

            HStack {
                Text(anexo.data.formatted(.dateTime.day().month(.abbreviated).year()))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(PapagaioTema.textoSecundario)

                Spacer()

                Button("Remover".localized, systemImage: "trash", role: .destructive, action: aoRemover)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                    .fixedSize(horizontal: true, vertical: false)
                    .buttonStyle(.plain)
                    .foregroundStyle(PapagaioTema.perigo)
            }
        }
        .padding(PapagaioTema.Espaco.largo)
        // A altura mínima mantém o tamanho habitual e permite crescer para acomodar nomes longos.
        .frame(maxWidth: .infinity, minHeight: 318, alignment: .topLeading)
        .cartaoPapagaio()
    }
}
