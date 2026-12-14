import PapagaioCore
import SwiftUI

struct CartaoFiltroDeConversa<Metadados: View>: View {
    let id: ArquivoID
    let titulo: String
    let selecionado: Bool
    let acao: () -> Void
    @ViewBuilder let metadados: Metadados

    /// A pasta tem prioridade sobre a cor do cartão e o acento padrão.
    private var corDeIdentidade: Color {
        if let pasta = PreferenciasVisuaisDoArquivo.pasta(id) {
            return AparenciaDasPastas.corResolvida(de: pasta).acentoSobreSuperficie
        }
        if AparenciaDoCartao.semCor(id) {
            return PapagaioTema.destaqueEscuro
        }
        if let escolhida = AparenciaDoCartao.cor(id) {
            return escolhida.acentoSobreSuperficie
        }
        return PapagaioTema.destaqueEscuro
    }

    var body: some View {
        Button(action: acao) {
            HStack(spacing: PapagaioTema.Espaco.medio) {
                Image(systemName: simbolo)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(corDeIdentidade)
                    .frame(width: 36, height: 36)

                VStack(alignment: .leading, spacing: PapagaioTema.Espaco.minimo) {
                    Text(titulo)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(selecionado ? corDeIdentidade : PapagaioTema.texto)

                    VStack(alignment: .leading, spacing: PapagaioTema.Espaco.minimo) {
                        metadados
                    }
                    .font(.callout.weight(.medium))
                    .foregroundStyle(PapagaioTema.textoSecundario)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, PapagaioTema.Espaco.largo)
            .padding(.leading, PapagaioTema.Espaco.curto)
            .frame(minWidth: 254, maxWidth: 254, minHeight: 82, alignment: .leading)
            .background(selecionado ? PapagaioTema.destaqueSuave.opacity(0.82) : PapagaioTema.superficie, in: RoundedRectangle(cornerRadius: PapagaioTema.raioDeControle, style: .continuous))
            .overlay(alignment: .leading) {
                Rectangle().fill(corDeIdentidade).frame(width: 4)
            }
            .overlay {
                RoundedRectangle(cornerRadius: PapagaioTema.raioDeControle, style: .continuous)
                    .stroke(selecionado ? PapagaioTema.destaque : PapagaioTema.borda, lineWidth: selecionado ? 2 : 1)
            }
            .clipShape(RoundedRectangle(cornerRadius: PapagaioTema.raioDeControle, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(selecionado ? "Desmarcar %@".localized(titulo) : "Marcar %@".localized(titulo))
    }

    private var simbolo: String {
        selecionado ? "bubble.left.and.text.bubble.right.fill" : "bubble.left"
    }
}
