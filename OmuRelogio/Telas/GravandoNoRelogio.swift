import SwiftUI

/// A gravação no pulso: a bola ouvindo, o tempo e três botões. Girar o pulso ou sair do app não a interrompe.
struct GravandoNoRelogio: View {
    let store: RelogioStore
    @Environment(\.dynamicTypeSize) private var tamanhoDoTexto
    @Environment(\.isLuminanceReduced) private var esmaecida
    @State private var descartando = false
    @State private var confirmando = false

    private var gravador: GravadorDoRelogio { store.gravador }

    var body: some View {
        GeometryReader { tela in
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                OrbeDeVoz(
                    medidor: store.medidor,
                    diametro: tela.size.height * (tamanhoDoTexto.isAccessibilitySize ? 0.28 : 0.36),
                    captando: !gravador.pausada && !esmaecida,
                    pausado: gravador.pausada
                )
                Spacer(minLength: 4)
                tempo
                legenda
                Spacer(minLength: 4)
                botoes.opacity(esmaecida ? 0 : 1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 6)
        .padding(.bottom, 4)
        .ignoresSafeArea(edges: .bottom)
        .task(id: gravador.marcaConfirmada) {
            guard gravador.marcaConfirmada != nil else { return }
            confirmando = true
            try? await Task.sleep(for: .seconds(1.4))
            confirmando = false
        }
        .confirmationDialog("Descartar a gravação?", isPresented: $descartando, titleVisibility: .visible) {
            Button("Descartar", role: .destructive) { gravador.descartar() }
        } message: {
            Text("Não dá para desfazer.")
        }
    }

    private var tempo: some View {
        // Com o pulso abaixado a tela muda poucas vezes: segundos parados pareceriam uma gravação travada.
        Text(esmaecida ? FormatadorDeTempo.duracao(max(60, gravador.tempo)) : FormatadorDeTempo.relogio(gravador.tempo))
            .font(.system(size: esmaecida ? 26 : 34, weight: .bold, design: .rounded))
            .monospacedDigit()
            .minimumScaleFactor(0.7)
            .lineLimit(1)
            .foregroundStyle(gravador.pausada ? OmuTema.textoSecundario : OmuTema.texto)
            .accessibilityLabel(gravador.pausada ? "Gravação pausada" : "Gravando")
            .accessibilityValue(FormatadorDeTempo.falado(gravador.tempo))
    }

    private var legenda: some View {
        Text(confirmando ? "Momento marcado" : gravador.aviso ?? (gravador.pausada ? "Pausada" : "Gravando"))
            .font(.footnote)
            .foregroundStyle(confirmando ? OmuTema.destaqueEscuro : OmuTema.textoSecundario)
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .minimumScaleFactor(0.8)
            .contentTransition(.opacity)
            .animation(OmuTema.Movimento.rapido, value: confirmando)
            .accessibilityHidden(!confirmando && gravador.aviso == nil)
    }

    private var botoes: some View {
        HStack(spacing: 10) {
            if gravador.pausada {
                botao("Continuar", "play.fill") { gravador.continuar() }
                botao("Descartar", "trash") { descartando = true }
            } else {
                botao("Pausar", "pause.fill") { gravador.pausar() }
                botao("Marcar este momento", "bookmark.fill") { gravador.marcar() }
                    .handGestureShortcut(.primaryAction)
            }
            botao("Concluir", "stop.fill", principal: true) { Task { await gravador.concluir() } }
        }
        .disabled(gravador.ocupado)
    }

    private func botao(_ nome: String, _ simbolo: String, principal: Bool = false, acao: @escaping () -> Void) -> some View {
        Button(action: acao) {
            Image(systemName: simbolo)
                .font(.system(size: 19, weight: .bold))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(principal ? .white : OmuTema.texto)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(principal ? OmuTema.gravar : OmuTema.superficieSuave, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(nome)
    }
}
