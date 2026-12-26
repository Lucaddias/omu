import SwiftUI

/// A bola no meio e, girando a coroa, as últimas conversas.
struct InicioNoRelogio: View {
    let store: RelogioStore
    @Environment(\.dynamicTypeSize) private var tamanhoDoTexto
    @State private var apagando: ArquivoDoRelogio?
    @State private var caminho: [UUID] = []

    var body: some View {
        NavigationStack(path: $caminho) {
            List {
                bola
                if !store.recentes.isEmpty { recentes }
            }
            .navigationDestination(for: UUID.self) { ConversaNoPulso(store: store, id: $0) }
        }
        .confirmacaoDeApagar($apagando) { store.apagar($0.id) }
        #if DEBUG
        .onAppear { if caminho.isEmpty { caminho = store.abertaNoComeco } }
        #endif
    }

    private var bola: some View {
        let diametro: CGFloat = tamanhoDoTexto.isAccessibilitySize ? 84 : 104
        let icone: CGFloat = tamanhoDoTexto.isAccessibilitySize ? 34 : 42
        let respiroInferior: CGFloat = store.recentes.isEmpty ? (tamanhoDoTexto.isAccessibilitySize ? 12 : 0) : 14
        return VStack(spacing: 10) {
            Button { Task { await store.gravador.iniciar() } } label: {
                ZStack {
                    BolaDeVoz(diametro: diametro).shadow(color: OmuTema.gravar.opacity(0.45), radius: 14)
                    if store.gravador.ocupado {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: "mic.fill").font(.system(size: icone, weight: .semibold)).foregroundStyle(.white)
                    }
                }
                .contentShape(Circle())
            }
            .buttonStyle(BolaNoPulso())
            .disabled(store.gravador.ocupado)
            .handGestureShortcut(.primaryAction)
            .accessibilityLabel(store.gravador.ocupado ? "Guardando a gravação" : "Gravar conversa")
            if store.recentes.isEmpty {
                Text("Toque na bola para gravar. A transcrição volta do iPhone.")
                    .font(.footnote)
                    .foregroundStyle(OmuTema.textoSecundario)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 6)
        .padding(.bottom, respiroInferior)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets())
    }

    private var recentes: some View {
        Section("Recentes") {
            ForEach(store.recentes) { arquivo in
                NavigationLink(value: arquivo.id) { LinhaDeRecente(arquivo: arquivo, situacao: store.situacao(de: arquivo)) }
                    .swipeActions {
                        Button("Apagar", systemImage: "trash", role: .destructive) { apagar(arquivo) }
                    }
            }
        }
    }

    private func apagar(_ arquivo: ArquivoDoRelogio) {
        // Com o texto no iPhone, some só a cópia do pulso.
        if arquivo.confirmadaNoIPhone { store.apagar(arquivo.id) } else { apagando = arquivo }
    }
}

private struct LinhaDeRecente: View {
    let arquivo: ArquivoDoRelogio
    let situacao: SituacaoDoRelogio

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(arquivo.titulo)
                .font(.headline)
                .foregroundStyle(OmuTema.texto)
                .lineLimit(2)
            if let frase = situacao.curta(aSalvo: arquivo.confirmadaNoIPhone) {
                Label(frase, systemImage: situacao.simbolo)
                    .foregroundStyle(situacao.falhou ? OmuTema.perigo : OmuTema.destaqueEscuro)
                    .labelStyle(.colado)
            } else {
                Text(arquivo.quando).foregroundStyle(OmuTema.textoSecundario)
            }
        }
        .font(.footnote)
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

/// Afunda um pouco ao toque, como a do iPhone.
private struct BolaNoPulso: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.93 : 1)
            .animation(.spring(response: 0.26, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

extension View {
    /// Só para a que ainda não chegou ao iPhone: apagada daqui, não existe mais em lugar nenhum.
    func confirmacaoDeApagar(_ arquivo: Binding<ArquivoDoRelogio?>, apagar: @escaping (ArquivoDoRelogio) -> Void) -> some View {
        confirmationDialog(
            "Apagar esta gravação?",
            isPresented: Binding { arquivo.wrappedValue != nil } set: { if !$0 { arquivo.wrappedValue = nil } },
            titleVisibility: .visible, presenting: arquivo.wrappedValue
        ) { atual in
            Button("Apagar", role: .destructive) { apagar(atual) }
        } message: { _ in
            Text("Ela ainda não chegou ao iPhone. Não dá para desfazer.")
        }
    }
}
