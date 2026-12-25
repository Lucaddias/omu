import SwiftUI

extension Antigo {
enum AbaOmuIOS: Hashable {
    case conversas
    case gravar
    case ajustes
}

struct OmuIOSRootView: View {
    @Bindable var store: OmuIOSStore
    @Environment(\.scenePhase) private var fase
    @State private var abaSelecionada: AbaOmuIOS = .conversas

    private var atividadeVisivel: String? {
        guard !(store.gravando && abaSelecionada == .gravar) else { return nil }
        return store.resumoDeAtividadeAtiva
    }

    var body: some View {
        ZStack {
            OmuIOSTema.fundo.ignoresSafeArea()

            switch abaSelecionada {
            case .conversas:
                BibliotecaIOSView(store: store, irParaGravacao: aoTocarBotaoGravar)
                    .transition(.opacity)
            case .gravar:
                GravacaoIOSView(
                    store: store,
                    aoDescartarGravacao: { abaSelecionada = .conversas }
                )
                .transition(.opacity)
            case .ajustes:
                ConfiguracoesIOSView(store: store)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.easeInOut(duration: 0.18), value: abaSelecionada)
        .tint(OmuIOSTema.destaqueEscuro)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 10) {
                if let atividade = atividadeVisivel {
                    barraDeAtividade(texto: atividade)
                        .padding(.horizontal, OmuIOSTema.Espaco.largo)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                BarraNavegacaoIOSView(
                    abaSelecionada: $abaSelecionada,
                    gravando: store.gravando,
                    pausado: store.pausado,
                    aoTocarGravar: aoTocarBotaoGravar
                )
            }
            .animation(.spring(response: 0.32, dampingFraction: 0.86), value: atividadeVisivel != nil)
        }
        .task {
            await store.inicializar()
        }
        .onChange(of: fase) { _, nova in
            // Ao voltar para o app, o que mudou nos outros aparelhos e o áudio que ficou para subir.
            guard nova == .active else { return }
            Task { await store.sincronizarComICloud() }
        }
    }

    private func aoTocarBotaoGravar() {
        if abaSelecionada != .gravar {
            abaSelecionada = .gravar
            if store.gravando { return }
        } else if store.gravando {
            Task {
                if await store.pararESalvarGravacao() != nil {
                    abaSelecionada = .conversas
                }
            }
            return
        }

        Task { await store.iniciarGravacao() }
    }

    private func barraDeAtividade(texto: String) -> some View {
        Button {
            if store.gravando {
                abaSelecionada = .gravar
            } else if store.baixandoModelo {
                abaSelecionada = .ajustes
            } else {
                abaSelecionada = .conversas
            }
        } label: {
            HStack(spacing: 10) {
                if store.gravando {
                    Circle()
                        .fill(store.pausado ? OmuIOSTema.aviso : OmuIOSTema.perigo)
                        .frame(width: 10, height: 10)
                } else {
                    ProgressView()
                        .controlSize(.small)
                        .tint(OmuIOSTema.destaqueEscuro)
                }

                Text(texto)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(OmuIOSTema.texto)
                    .lineLimit(1)

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(OmuIOSTema.textoSecundario)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay {
                Capsule()
                    .stroke(OmuIOSTema.borda.opacity(0.6), lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.08), radius: 10, y: 4)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(texto)
    }
}
}
