import SwiftUI

enum AbaOmuIOS: Hashable {
    case conversas
    case gravar
    case ajustes
}

struct OmuIOSRootView: View {
    @Bindable var store: OmuIOSStore
    @State private var abaSelecionada: AbaOmuIOS = .conversas

    var body: some View {
        ZStack {
            switch abaSelecionada {
            case .conversas:
                BibliotecaIOSView(store: store, irParaGravacao: aoTocarBotaoGravar)
            case .gravar:
                GravacaoIOSView(
                    store: store,
                    aoDescartarGravacao: { abaSelecionada = .conversas },
                    aoConcluirGravacao: { _ in abaSelecionada = .conversas }
                )
            case .ajustes:
                ConfiguracoesIOSView(store: store)
            }
        }
        .tint(OmuIOSTema.destaqueEscuro)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 8) {
                if let atividade = store.resumoDeAtividadeAtiva,
                   !(store.gravando && abaSelecionada == .gravar) {
                    barraDeAtividade(texto: atividade)
                        .padding(.horizontal, OmuIOSTema.Espaco.largo)
                }

                BarraNavegacaoIOSView(
                    abaSelecionada: $abaSelecionada,
                    gravando: store.gravando,
                    pausado: store.pausado,
                    aoTocarGravar: aoTocarBotaoGravar
                )
            }
        }
        .task {
            await store.inicializar()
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
                    .stroke(OmuIOSTema.borda, lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.08), radius: 10, y: 4)
        }
        .buttonStyle(.plain)
    }
}
