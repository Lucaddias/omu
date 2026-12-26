import SwiftUI

/// Em que pé está a conversa, com o motivo e o botão que resolve. O mesmo
/// cartão serve para transcrevendo, esperando, sem fala e falha.
struct CartaoDeSituacao: View {
    let situacao: SituacaoDaConversa
    var andamento: AndamentoEstimado?
    var aoAgir: (SituacaoDaConversa.Acao) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: OmuTema.Espaco.medio) {
            HStack(alignment: .top, spacing: OmuTema.Espaco.medio) {
                icone
                VStack(alignment: .leading, spacing: OmuTema.Espaco.minimo) {
                    TextoComAndamento(texto: situacao.titulo, andamento: andamento)
                        .font(OmuTema.Tipo.destaque)
                        .foregroundStyle(OmuTema.texto)
                    if let detalhe = situacao.detalhe {
                        Text(detalhe)
                            .font(OmuTema.Tipo.apoio)
                            .foregroundStyle(OmuTema.textoSecundario)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .accessibilityElement(children: .combine)

            if let acao = situacao.acao {
                let lado = Plataforma.comTeclado
                    ? AnyLayout(HStackLayout(spacing: OmuTema.Espaco.curto))
                    : AnyLayout(VStackLayout(spacing: OmuTema.Espaco.curto))
                lado {
                    Button(acao.titulo) { aoAgir(acao) }
                        .buttonStyle(.omuPrincipal(larguraTotal: true))
                    if let outra = situacao.outraAcao {
                        Button(outra.titulo) { aoAgir(outra) }
                            .buttonStyle(.omuSecundario(larguraTotal: true))
                    }
                }
            }
        }
        .padding(OmuTema.Espaco.largo)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cartaoOmu()
    }

    @ViewBuilder
    private var icone: some View {
        if situacao.estaTrabalhando {
            ProgressView()
                .tint(OmuTema.destaqueEscuro)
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
        if case .falhou = situacao { OmuTema.perigo } else { OmuTema.destaqueEscuro }
    }
}
