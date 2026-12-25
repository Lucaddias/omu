import SwiftUI

struct EquipesNosAjustes: View {
    let store: OmuIOSStore
    @State private var mostrandoConvite = false
    @State private var trocando = false

    private var equipes: EquipesIOS { store.equipes }
    private var ocupada: Bool { equipes.carregando || trocando }

    var body: some View {
        TelaDeAjustes {
            ExplicacaoDeAjustes("No iPhone, você pode consultar as conversas da equipe. Use o Mac para editar ou compartilhar conversas com ela.")
            GrupoDeAjustes("Seus espaços") {
                Button { ativar(nil) } label: {
                    LinhaDeAjustes("Pessoal", simbolo: "person", valor: equipes.espacoAtivo == nil ? "Ativo" : nil)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(equipes.espacoAtivo == nil ? .isSelected : [])
                .disabled(ocupada)

                ForEach(equipes.equipes) { equipe in
                    LinhaDeEquipeNosAjustes(
                        equipe: equipe, ativa: equipes.espacoAtivo?.id == equipe.id,
                        ativar: { ativar(equipe) },
                        sair: {
                            equipes.sair(equipe)
                            equipes.erro = nil
                            store.avisos.mostrar("“\(equipe.nome)” foi removida da lista neste iPhone")
                        }
                    )
                    .disabled(ocupada)
                }
            }
            if equipes.equipes.isEmpty {
                ExplicacaoDeAjustes("Você ainda não entrou em uma equipe. Peça um código a quem administra a equipe.")
            }
            if ocupada {
                ProgressView("Carregando conversas da equipe…")
            } else if let erro = equipes.erro {
                ExplicacaoDeAjustes(erro, erro: true)
                if let equipe = equipes.espacoAtivo {
                    Button("Tentar carregar de novo") { ativar(equipe) }
                        .buttonStyle(.omuSecundario)
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            RodapeDosAjustes {
                Button("Entrar com código") {
                    equipes.erro = nil
                    mostrandoConvite = true
                }
                .buttonStyle(.omuPrincipal(larguraTotal: true))
                .disabled(ocupada)
            }
        }
        .sheet(isPresented: $mostrandoConvite) {
            ConviteDeEquipeNosAjustes(entrar: entrar, avisos: store.avisos)
        }
    }

    private func ativar(_ equipe: EquipeDisponivel?) {
        guard !ocupada else { return }
        guard equipe?.zonaCloudKit == nil || store.icloud.ligado else {
            equipes.erro = "O iCloud está desligado neste iPhone."
            return
        }
        trocando = true
        Task {
            await equipes.ativar(equipe)
            trocando = false
        }
    }

    private func entrar(_ codigo: String) async -> String? {
        guard store.icloud.ligado else {
            return "O iCloud está desligado neste iPhone. Confira sua Conta Apple nos Ajustes."
        }
        guard await equipes.entrar(codigo: codigo) else {
            let erro = equipes.erro
            equipes.erro = nil
            return erro ?? "Não foi possível entrar na equipe. Confira o código e tente de novo."
        }
        return nil
    }
}

private struct LinhaDeEquipeNosAjustes: View {
    let equipe: EquipeDisponivel
    let ativa: Bool
    let ativar: () -> Void
    let sair: () -> Void
    @State private var confirmarSaida = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: ativar) {
                LinhaDeAjustes(equipe.nome, simbolo: "person.2", valor: ativa ? "Ativa" : nil)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(ativa ? .isSelected : [])
            Button("Sair da equipe") { confirmarSaida = true }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(OmuIOSTema.perigo)
                .frame(minHeight: OmuIOSTema.alvoDeToque)
                .accessibilityLabel("Sair da equipe \(equipe.nome)")
                .confirmationDialog(
                    "Sair de “\(equipe.nome)” neste iPhone?", isPresented: $confirmarSaida, titleVisibility: .visible
                ) {
                    Button("Sair da equipe", role: .destructive, action: sair)
                    Button("Cancelar", role: .cancel) {}
                } message: {
                    Text("A equipe sai da lista neste iPhone. Nada é apagado do iCloud e o compartilhamento continua ativo.")
                }
        }
    }
}
