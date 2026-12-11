import SwiftUI

struct BarraNavegacaoIOSView: View {
    @Binding var abaSelecionada: AbaOmuIOS
    let gravando: Bool
    let pausado: Bool
    let aoTocarGravar: () -> Void

    private var podeConcluir: Bool { gravando && abaSelecionada == .gravar }

    private var rotuloDeGravacao: String {
        if podeConcluir { return "Concluir gravação" }
        return gravando ? "Abrir gravação" : "Gravar"
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: OmuIOSTema.Espaco.medio) {
            botaoDeAba(.ajustes, titulo: "Configurações", simbolo: "gearshape")
                .frame(maxWidth: .infinity)
                .padding(.bottom, 6)

            Button(action: aoTocarGravar) {
                Image(systemName: podeConcluir ? "stop.fill" : "mic.fill")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(OmuIOSTema.textoSobrePrimario)
                    .frame(width: 66, height: 66)
                    .background(OmuIOSTema.perigo, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(rotuloDeGravacao)
            .accessibilityValue(gravando ? (pausado ? "Pausada" : "Em andamento") : "")

            botaoDeAba(.conversas, titulo: "Conversas", simbolo: "bubble.left.and.text.bubble.right")
                .frame(maxWidth: .infinity)
                .padding(.bottom, 6)
        }
        .padding(.horizontal, OmuIOSTema.Espaco.largo)
        .padding(.bottom, OmuIOSTema.Espaco.curto)
        .background(alignment: .bottom) {
            // A superfície começa abaixo do topo do botão. O botão ocupa toda a sua altura no HStack.
            Color.clear
                .frame(height: 56)
                .background(OmuIOSTema.superficie, ignoresSafeAreaEdges: .bottom)
        }
    }

    private func botaoDeAba(_ aba: AbaOmuIOS, titulo: String, simbolo: String) -> some View {
        let selecionada = abaSelecionada == aba
        return Button {
            abaSelecionada = aba
        } label: {
            Image(systemName: simbolo)
                .font(.body.weight(.semibold))
                .foregroundStyle(selecionada ? OmuIOSTema.destaqueEscuro : OmuIOSTema.textoSecundario)
                .frame(width: 48, height: 48)
                .background(selecionada ? OmuIOSTema.destaqueSuave : OmuIOSTema.superficieSuave, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(titulo)
        .accessibilityAddTraits(selecionada ? .isSelected : [])
    }
}
