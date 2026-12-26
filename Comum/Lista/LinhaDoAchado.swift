import PapagaioCore
import SwiftUI

/// Um resultado: a conversa em cima; embaixo, o que foi dito e onde.
struct LinhaDoAchado: View {
    let achado: AchadoDaBusca
    let termo: String
    let regua: ReguaDeDatas
    let pasta: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(achado.cartao.titulo, destacando: achado.tituloCasa ? termo : "")
                .font(OmuTema.Tipo.destaque)
                .foregroundStyle(OmuTema.texto)
                .fixedSize(horizontal: false, vertical: true)
            MetadadosDaConversa(
                quando: regua.quando(achado.cartao.criadoEm),
                duracao: achado.origem == .titulo ? FormatadorDeTempo.duracao(achado.cartao.duracao) : nil,
                pasta: pasta
            )
            .padding(.top, OmuTema.Espaco.minimo)
            if achado.origem != .titulo {
                trecho.padding(.top, 10)
            }
        }
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        // Sem isto, o traço entre as linhas começa no texto da origem.
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(achado.cartao.titulo)
        .accessibilityValue(valorFalado)
        .accessibilityHint(achado.inicio == nil ? "" : "Abre neste ponto da conversa".localized)
    }

    /// O que foi dito, como uma citação: a barra ao lado separa a fala da
    /// pessoa do que é do app.
    private var trecho: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(recorte, destacando: termo)
                .font(OmuTema.Tipo.apoio)
                .foregroundStyle(OmuTema.texto)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                Label(origem, systemImage: simbolo)
                    .foregroundStyle(OmuTema.destaqueEscuro)
                    .fontWeight(.semibold)
                if let outras = Self.outrasFalas(achado) {
                    Text(outras).foregroundStyle(OmuTema.textoSecundario)
                }
            }
            .font(OmuTema.Tipo.relogio)
            .monospacedDigit()
            .labelIconToTitleSpacing(5)
        }
        .padding(.leading, OmuTema.Espaco.medio)
        .overlay(alignment: .leading) {
            Capsule().fill(OmuTema.destaque).frame(width: 3)
        }
    }

    /// Mais curto que o do núcleo: em três linhas, o termo está sempre à vista.
    private var recorte: String {
        BuscaDeConversas.recorte(achado.texto, em: termo, limite: 120) ?? achado.texto
    }

    private var origem: String {
        let tempo = achado.inicio.map(FormatadorDeTempo.relogio)
        return switch achado.origem {
        case .fala: tempo.map { "Dito em %@".localized($0) } ?? "Dito na conversa".localized
        case .nota: tempo.map { "Nota em %@".localized($0) } ?? "Nota".localized
        case .resumo: "Resumo".localized
        case .titulo: "Título".localized
        }
    }

    private var simbolo: String {
        switch achado.origem {
        case .fala: "waveform"
        case .nota: "pencil.line"
        case .resumo: "text.alignleft"
        case .titulo: "textformat"
        }
    }

    /// As outras falas com o termo, além da que aparece.
    static func outrasFalas(_ achado: AchadoDaBusca) -> String? {
        let outras = achado.falasComTermo - (achado.origem == .fala ? 1 : 0)
        guard outras > 0 else { return nil }
        return outras == 1 ? "+1 fala".localized : "+%d falas".localized(outras)
    }

    var valorFalado: String {
        var partes: [String] = []
        let falado = achado.inicio.map(FormatadorDeTempo.falado)
        switch achado.origem {
        case .fala: partes.append(falado.map { "Dito em %@: %@".localized($0, recorte) } ?? "Dito: %@".localized(recorte))
        case .nota: partes.append(falado.map { "Nota em %@: %@".localized($0, recorte) } ?? "Nota: %@".localized(recorte))
        case .resumo: partes.append("No resumo: %@".localized(recorte))
        case .titulo: break
        }
        if let outras = Self.outrasFalas(achado) {
            partes.append(outras.replacingOccurrences(of: "+", with: "e em mais ".localized))
        }
        partes.append(regua.quandoFalado(achado.cartao.criadoEm))
        if let pasta { partes.append("pasta %@".localized(pasta)) }
        return partes.joined(separator: ", ")
    }
}
