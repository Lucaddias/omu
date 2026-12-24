import SwiftUI

/// As conversas que a equipe compartilhou. No iPhone são só para ler.
struct ConversasDaEquipeIOS: View {
    let store: OmuIOSStore
    var topo: TopoDaLista?

    private var equipes: EquipesIOS { store.equipes }

    var body: some View {
        if equipes.carregando, equipes.cartoes.isEmpty {
            EsqueletoDaListaIOS()
        } else {
            ListaDeConversasIOS(store: store, cartoes: equipes.cartoes, mostrarPasta: false, topo: topo) {
                if let erro = equipes.erro {
                    AvisoDaEquipeIOS(
                        temConversas: !equipes.cartoes.isEmpty, motivo: erro, tentando: equipes.carregando
                    ) {
                        Task { await equipes.atualizar() }
                    }
                }
            } vazio: {
                if equipes.erro == nil {
                    VazioComPapagaioIOS(
                        pose: .descansando,
                        titulo: "Nada compartilhado ainda",
                        mensagem: "O que a equipe compartilhar pelo Ōmu do Mac aparece aqui, para ler e buscar."
                    )
                }
            }
        }
    }
}

/// O que deu errado ao baixar, sem esconder o que já estava aqui.
struct AvisoDaEquipeIOS: View {
    let temConversas: Bool
    let motivo: String
    let tentando: Bool
    let aoTentar: () -> Void

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: OmuIOSTema.Espaco.medio) {
                HStack(alignment: .firstTextBaseline, spacing: OmuIOSTema.Espaco.curto) {
                    Image(systemName: "exclamationmark.icloud")
                        .foregroundStyle(OmuIOSTema.perigo)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: OmuIOSTema.Espaco.minimo) {
                        Text(temConversas ? "Pode haver conversas mais novas" : "As conversas da equipe não chegaram")
                            .font(.headline)
                            .foregroundStyle(OmuIOSTema.texto)
                        Text(motivo)
                            .font(.subheadline)
                            .foregroundStyle(OmuIOSTema.textoSecundario)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                Button(tentando ? "Tentando…" : "Tentar de novo", action: aoTentar)
                    .buttonStyle(.omuSecundario)
                    .disabled(tentando)
            }
            .padding(.vertical, OmuIOSTema.Espaco.curto)
            .linhaOmu()
        }
    }
}
