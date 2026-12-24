import SwiftUI

/// Em que pé está a conversa, com o motivo e o botão que resolve. O mesmo
/// cartão serve para transcrevendo, esperando, sem fala e falha.
struct CartaoDeSituacao: View {
    let situacao: SituacaoDaConversa
    var aoAgir: (SituacaoDaConversa.Acao) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: OmuIOSTema.Espaco.medio) {
            HStack(alignment: .top, spacing: OmuIOSTema.Espaco.medio) {
                icone
                VStack(alignment: .leading, spacing: OmuIOSTema.Espaco.minimo) {
                    Text(situacao.titulo)
                        .font(.headline)
                        .foregroundStyle(OmuIOSTema.texto)
                    if let detalhe = situacao.detalhe {
                        Text(detalhe)
                            .font(.subheadline)
                            .foregroundStyle(OmuIOSTema.textoSecundario)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .accessibilityElement(children: .combine)

            if let acao = situacao.acao {
                VStack(spacing: OmuIOSTema.Espaco.curto) {
                    Button(acao.titulo) { aoAgir(acao) }
                        .buttonStyle(.omuPrincipal(larguraTotal: true))
                    if let outra = situacao.outraAcao {
                        Button(outra.titulo) { aoAgir(outra) }
                            .buttonStyle(.omuSecundario(larguraTotal: true))
                    }
                }
            }
        }
        .padding(OmuIOSTema.Espaco.largo)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cartaoOmu()
    }

    @ViewBuilder
    private var icone: some View {
        if situacao.estaTrabalhando {
            ProgressView()
                .tint(OmuIOSTema.destaqueEscuro)
                .frame(width: 24, height: 24)
        } else {
            Image(systemName: situacao.simbolo)
                .font(.title3)
                .foregroundStyle(cor)
                .frame(width: 24, height: 24)
                .accessibilityHidden(true)
        }
    }

    private var cor: Color {
        if case .falhou = situacao { OmuIOSTema.perigo } else { OmuIOSTema.destaqueEscuro }
    }
}
