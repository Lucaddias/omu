import SwiftUI

/// Em que espaço a pessoa está, no alto da barra lateral, e o sino com o que aconteceu enquanto ela não olhava.
struct SeletorDeConta: View {
    let perfil: PerfilViewModel
    let contexto: ContextoDaConta
    let equipeAtiva: EquipeDisponivel?
    let equipes: [EquipeDisponivel]
    let notificacoes: NotificacoesViewModel
    let gravando: Bool
    let processando: Bool
    var trocaDeEspacoBloqueada: Bool = false
    let aoUsarPerfil: () -> Void
    let aoUsarEquipe: (EquipeDisponivel) -> Void
    let aoGerenciarPerfil: () -> Void
    let aoGerenciarEquipe: () -> Void
    let aoSair: () -> Void

    @State private var mostrandoAvisos = false

    private var naEquipe: Bool { contexto == .equipe && equipeAtiva != nil }
    private var titulo: String { naEquipe ? equipeAtiva?.nome ?? "" : perfil.nome.isEmpty ? "Pessoal".localized : perfil.nome }

    var body: some View {
        HStack(spacing: 4) {
            Menu {
                Button("Pessoal".localized, systemImage: naEquipe ? "person" : "checkmark", action: aoUsarPerfil)
                    .disabled(trocaDeEspacoBloqueada)
                ForEach(equipes) { equipe in
                    Button(
                        equipe.nome, systemImage: naEquipe && equipe.id == equipeAtiva?.id ? "checkmark" : "person.3"
                    ) { aoUsarEquipe(equipe) }
                        .disabled(trocaDeEspacoBloqueada)
                }
                Divider()
                Button("Perfil e equipes…".localized, systemImage: "person.crop.circle", action: aoGerenciarPerfil)
                if !equipes.isEmpty {
                    Button("Gerenciar a equipe…".localized, systemImage: "person.3.sequence", action: aoGerenciarEquipe)
                }
                Divider()
                if perfil.conectado {
                    Button("Sair".localized, systemImage: "rectangle.portrait.and.arrow.right", action: aoSair)
                        .disabled(trocaDeEspacoBloqueada)
                } else {
                    Button("Entrar com Apple".localized, systemImage: "apple.logo", action: perfil.entrar)
                }
            } label: {
                HStack(spacing: 8) {
                    avatar
                    Text(titulo).font(OmuTema.Tipo.destaque).foregroundStyle(OmuTema.texto).lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(OmuTema.textoSecundario)
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .help(
                trocaDeEspacoBloqueada
                    ? "Finalize a gravação em andamento antes de trocar de espaço.".localized
                    : "Trocar de espaço".localized
            )

            Button { mostrandoAvisos = true } label: {
                Image(systemName: notificacoes.naoLidas > 0 ? "bell.badge.fill" : "bell")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(
                        notificacoes.naoLidas > 0 ? OmuTema.gravar : OmuTema.textoSecundario, OmuTema.textoSecundario
                    )
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 28, height: 28)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Notificações".localized)
            .accessibilityLabel("Notificações".localized)
            .accessibilityValue(notificacoes.naoLidas == 0 ? "" : "%d não lidas".localized(notificacoes.naoLidas))
            .popover(isPresented: $mostrandoAvisos, arrowEdge: .bottom) {
                ListaDeNotificacoesDoApp(
                    notificacoes: notificacoes.itens, processandoBiblioteca: processando, gravando: gravando,
                    aoLimpar: notificacoes.limpar
                )
                .onDisappear(perform: notificacoes.marcarComoLidas)
            }
        }
        .padding(.leading, 6)
        #if DEBUG
        .task {
            guard Demonstracao.ativa, Demonstracao.abrir == .avisos else { return }
            try? await Task.sleep(for: .milliseconds(350))
            mostrandoAvisos = true
        }
        #endif
    }

    private var avatar: some View {
        Group {
            if naEquipe {
                Image(systemName: "person.3.fill").font(.system(size: 10, weight: .semibold))
            } else if let imagem = perfil.avatarImagem {
                Image(nsImage: imagem).resizable().scaledToFill()
            } else {
                Image(systemName: "person.fill").font(.system(size: 12, weight: .semibold))
            }
        }
        .foregroundStyle(OmuTema.destaqueEscuro)
        .frame(width: 26, height: 26)
        .background(OmuTema.destaqueSuave)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}
