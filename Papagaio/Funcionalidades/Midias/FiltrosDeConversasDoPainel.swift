import PapagaioCore
import SwiftUI

struct CabecalhoDoPainelDeConversas: View {
    let titulo: String
    let texto: String
    let ajuda: String

    var body: some View {
        HStack(alignment: .center, spacing: PapagaioTema.Espaco.curto) {
            Text(titulo)
                .font(PapagaioTema.Tipo.tituloDePagina)
                .foregroundStyle(PapagaioTema.texto)

            // Alinha o círculo ao centro óptico do título em negrito.
            BotaoDeAjudaPapagaio(
                texto: texto,
                ajuda: ajuda,
                largura: 280
            )
            .offset(y: 3)

            Spacer(minLength: 0)
        }
        .padding(PapagaioTema.Espaco.secao)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            PapagaioTema.superficie,
            in: RoundedRectangle(cornerRadius: PapagaioTema.raioDeCard, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: PapagaioTema.raioDeCard, style: .continuous)
                .stroke(PapagaioTema.borda, lineWidth: 1.5)
        }
        .shadow(color: .black.opacity(0.06), radius: 10, y: 3)
    }
}

struct SeletorDeConversasDoPainel<Cartoes: View>: View {
    let quantidade: Int
    @Binding var selecao: Set<ArquivoID>
    @ViewBuilder let cartoes: Cartoes

    var body: some View {
        VStack(alignment: .leading, spacing: PapagaioTema.Espaco.medio) {
            HStack {
                Text("Todas as conversas".localized)
                    .font(.caption.weight(.bold))
                    .textCase(.uppercase)
                    .foregroundStyle(PapagaioTema.textoSecundario)

                Text("\(quantidade) \(quantidade == 1 ? "Conversa".localized : "Conversas".localized)")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(PapagaioTema.textoSecundario)
                    .padding(.horizontal, PapagaioTema.Espaco.curto)
                    .padding(.vertical, PapagaioTema.Espaco.minimo)
                    .background(PapagaioTema.superficieSuave, in: Capsule())

                if !selecao.isEmpty {
                    Button("Limpar seleção".localized) {
                        withAnimation(.snappy(duration: 0.18)) {
                            selecao.removeAll()
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(PapagaioTema.destaqueEscuro)
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: PapagaioTema.Espaco.medio) {
                    cartoes
                }
                .padding(.vertical, PapagaioTema.Espaco.minimo)
            }
            .desvanecerNasBordasHorizontais()
        }
    }
}

extension Binding where Value == Set<ArquivoID> {
    func alternarConversa(_ id: ArquivoID) {
        withAnimation(.snappy(duration: 0.18)) {
            if wrappedValue.contains(id) {
                wrappedValue.remove(id)
            } else {
                wrappedValue.insert(id)
            }
        }
    }
}
