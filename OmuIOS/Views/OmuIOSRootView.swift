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
        TabView(selection: $abaSelecionada) {
            BibliotecaIOSView(
                store: store,
                irParaGravacao: { abaSelecionada = .gravar }
            )
            .tabItem {
                Label("Conversas", systemImage: "bubble.left.and.text.bubble.right")
            }
            .tag(AbaOmuIOS.conversas)

            GravacaoIOSView(
                store: store,
                aoConcluirGravacao: { _ in
                    abaSelecionada = .conversas
                }
            )
            .tabItem {
                Label("Gravar", systemImage: "mic.fill")
            }
            .tag(AbaOmuIOS.gravar)

            ConfiguracoesIOSView(store: store)
                .tabItem {
                    Label("Ajustes", systemImage: "gearshape")
                }
                .tag(AbaOmuIOS.ajustes)
        }
        .tint(OmuIOSTema.destaqueEscuro)
        .overlay(alignment: .bottom) {
            if let atividade = store.resumoDeAtividadeAtiva {
                barraDeAtividade(texto: atividade)
                    .padding(.horizontal, OmuIOSTema.Espaco.largo)
                    .padding(.bottom, 64)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: store.resumoDeAtividadeAtiva)
        .task {
            await store.inicializar()
        }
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
