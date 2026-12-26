import SwiftUI
import UIKit

/// A barra do rodapé: uma peça só, com o botão de gravar no bump central.
struct BarraDeAbasIOS: View {
    let navegador: NavegadorIOS
    let gravador: GravadorIOS
    var medidas = MedidasDaBarra.padrao
    /// A abertura esconde o botão enquanto a bola ainda está no ar.
    var mostraBola = true
    let espacoDaBola: Namespace.ID
    let idDaBola: String
    let aoTocarGravar: () -> Void

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            botaoDeAba(.conversas, titulo: "Conversas", simbolo: "waveform")
            BotaoDeGravar(estado: .init(gravador), diametro: medidas.bola, aoTocar: aoTocarGravar)
                // A tela de gravação cresce a partir da bola e volta para ela.
                .matchedTransitionSource(id: idDaBola, in: espacoDaBola) {
                    $0.clipShape(.rect(cornerRadius: medidas.bola / 2))
                }
                .opacity(mostraBola ? 1 : 0)
                .padding(.horizontal, OmuIOSTema.Espaco.curto)
                .frame(height: medidas.alturaTotal)
            botaoDeAba(.pastas, titulo: "Pastas", simbolo: "folder")
        }
        .padding(.horizontal, OmuIOSTema.Espaco.medio)
        .frame(height: medidas.alturaTotal, alignment: .bottom)
        .frame(maxWidth: medidas.flutuante ? OmuIOSTema.Largura.barra : .infinity)
        .background { fundo }
    }

    private var forma: FormaDaBarraComBump {
        FormaDaBarraComBump(
            bump: medidas.bump, larguraDoBump: medidas.larguraDoBump,
            raio: medidas.flutuante ? 30 : 0
        )
    }

    private var fundo: some View {
        GeometryReader { geo in
            let borda = CGRect(origin: .zero, size: geo.size)
            forma
                .fill(OmuIOSTema.superficie)
                .shadow(color: .black.opacity(0.10), radius: 14, y: medidas.flutuante ? 4 : -3)
                .overlay {
                    forma.contornoSuperior(em: borda)
                        .stroke(OmuIOSTema.borda.opacity(0.6), lineWidth: 0.5)
                }
        }
        .ignoresSafeArea(edges: medidas.flutuante ? [] : .bottom)
    }

    private func botaoDeAba(_ aba: AbaOmuIOS, titulo: String, simbolo: String) -> some View {
        let selecionada = navegador.aba == aba
        return Button {
            if !selecionada { UISelectionFeedbackGenerator().selectionChanged() }
            navegador.escolher(aba)
        } label: {
            VStack(spacing: 4) {
                Image(systemName: simbolo)
                    .font(.system(size: 21, weight: .semibold))
                    .symbolVariant(selecionada ? .fill : .none)
                    .frame(height: 24)
                Text(titulo)
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
            }
            // Como nas barras do sistema, o texto não cresce sem limite:
            // segurar o dedo mostra a versão grande.
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .foregroundStyle(selecionada ? OmuIOSTema.destaqueEscuro : OmuIOSTema.textoSecundario)
            .frame(maxWidth: .infinity, minHeight: OmuIOSTema.alvoDeToque)
            .frame(height: medidas.altura)
            .contentShape(Rectangle())
            // Sem isto o texto vira um segundo botão com o mesmo nome.
            .accessibilityHidden(true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(titulo)
        .accessibilityAddTraits(selecionada ? .isSelected : [])
        .accessibilityShowsLargeContentViewer { Label(titulo, systemImage: simbolo) }
    }
}

extension EstadoDaBola {
    @MainActor
    init(_ gravador: GravadorIOS) {
        self.init(emCurso: gravador.emCurso, captando: gravador.captando, segundos: gravador.segundos)
        if case .interrompido = gravador.estado { parou = true }
    }
}
