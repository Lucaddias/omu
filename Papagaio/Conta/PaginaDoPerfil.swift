import AppKit
import SwiftUI

/// Quem está usando o Ōmu neste Mac, as equipes de que participa e a conta.
struct PaginaDoPerfil: View {
    let perfil: PerfilViewModel
    let equipeAtiva: EquipeDisponivel?
    let equipes: [EquipeDisponivel]
    let avisos: Avisos
    var trocaDeEspacoBloqueada: Bool = false
    let aoUsarEquipe: (EquipeDisponivel) -> Void
    let aoGerenciarEquipe: (EquipeDisponivel) -> Void
    let aoCriarEquipe: (String) -> Void
    let aoEntrarComCodigo: (String) -> Void
    let aoSair: () -> Void
    let aoExcluirConta: () async throws -> Void

    @State private var nome = ""
    @State private var email = ""
    @State private var criandoEquipe = false
    @State private var entrando = false
    @State private var textoDaEquipe = ""
    @State private var excluindo = false
    @State private var ocupado = false
    @FocusState private var campo: Campo?

    private enum Campo { case nome, email }

    var body: some View {
        PaginaDoMac(titulo: "Perfil e equipes".localized, rola: false, largura: .formulario) {
            if ocupado { ProgressView().controlSize(.small) }
        } conteudo: {
            Form {
                voce
                minhasEquipes
                conta
            }
            .formularioDaPagina()
            .disabled(ocupado)
        }
        .tint(OmuTema.destaqueEscuro)
        // Os campos seguem o perfil enquanto a página existe: ele muda com ela aberta ao entrar com a Apple.
        .onChange(of: perfil.nome, initial: true) { nome = perfil.nome }
        .onChange(of: perfil.email, initial: true) { email = perfil.email }
        .onChange(of: campo) { antes, _ in if antes != nil { guardar() } }
        .onDisappear(perform: guardar)
        .alert("Criar equipe".localized, isPresented: $criandoEquipe) {
            TextField("Nome da equipe".localized, text: $textoDaEquipe)
            Button("Criar".localized) { aoCriarEquipe(textoDaEquipe) }
            Button("Cancelar".localized, role: .cancel) {}
        } message: {
            Text("Quem entrar vê e muda as conversas que você compartilhar com ela.".localized)
        }
        .alert("Entrar em uma equipe".localized, isPresented: $entrando) {
            TextField("Código".localized, text: $textoDaEquipe)
            Button("Entrar".localized) { aoEntrarComCodigo(textoDaEquipe) }
            Button("Cancelar".localized, role: .cancel) {}
        } message: {
            Text("Peça o código a quem criou a equipe.".localized)
        }
        .confirmationDialog("Excluir o perfil deste Mac?".localized, isPresented: $excluindo) {
            Button("Excluir o perfil e os dados pessoais".localized, role: .destructive) { excluir() }
        } message: {
            Text("Saem daqui o perfil, as conversas pessoais com áudio, texto, notas e tarefas, e as conexões com Google Calendar e Granola. O que é das equipes e as preferências do app ficam. Não dá para desfazer.".localized)
        }
    }

    private var voce: some View {
        Section {
            HStack(spacing: OmuTema.Espaco.largo) {
                foto
                VStack(alignment: .leading, spacing: OmuTema.Espaco.curto) {
                    TextField("Nome".localized, text: $nome, prompt: Text("Seu nome".localized)).focused($campo, equals: .nome)
                    TextField("E-mail".localized, text: $email, prompt: Text("voce@exemplo.com".localized)).focused($campo, equals: .email)
                }
                .onSubmit(guardar)
            }
            .padding(.vertical, OmuTema.Espaco.minimo)
        } footer: {
            ExplicacaoNosAjustes("É o nome que aparece no alto da barra lateral e, nas equipes, para as outras pessoas.".localized)
        }
    }

    private var foto: some View {
        Button(action: escolherFoto) {
            Group {
                if let imagem = perfil.avatarImagem {
                    Image(nsImage: imagem).resizable().scaledToFill()
                } else {
                    Image(systemName: "person.fill").font(.system(size: 26)).foregroundStyle(OmuTema.destaqueEscuro)
                }
            }
            .frame(width: 64, height: 64)
            .background(OmuTema.destaqueSuave)
            .clipShape(Circle())
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: "pencil.circle.fill")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(OmuTema.textoSobrePrimario, OmuTema.preenchimentoPrimario)
                    .font(.system(size: 20))
            }
        }
        .buttonStyle(.plain)
        .help("Trocar a foto".localized)
        .accessibilityLabel("Trocar a foto".localized)
    }

    private var minhasEquipes: some View {
        Section {
            ForEach(equipes) { equipe in
                LabeledContent {
                    if equipe.id == equipeAtiva?.id {
                        Label("Em uso".localized, systemImage: "checkmark").foregroundStyle(OmuTema.sucesso)
                    } else {
                        Button("Usar".localized) { aoUsarEquipe(equipe) }
                            .disabled(trocaDeEspacoBloqueada)
                    }
                    Button("Gerenciar…".localized) { aoGerenciarEquipe(equipe) }
                        .disabled(trocaDeEspacoBloqueada && equipe.id != equipeAtiva?.id)
                } label: {
                    Text(equipe.nome)
                    ExplicacaoNosAjustes(equipe.papelEMembros)
                }
            }
            HStack {
                Button("Criar equipe…".localized) { textoDaEquipe = ""; criandoEquipe = true }
                Button("Entrar com código…".localized) { textoDaEquipe = ""; entrando = true }
            }
        } header: {
            Text("Equipes".localized)
        } footer: {
            if equipes.isEmpty {
                ExplicacaoNosAjustes("Numa equipe, as conversas que você compartilha aparecem no Mac e no iPhone de todo mundo.".localized)
            }
        }
    }

    private var conta: some View {
        Section("Conta".localized) {
            LabeledContent {
                if perfil.conectado {
                    Button("Sair".localized, action: aoSair)
                        .disabled(trocaDeEspacoBloqueada)
                } else {
                    Button("Entrar com Apple".localized, action: perfil.entrar)
                }
            } label: {
                Text("Conta Apple".localized)
                ExplicacaoNosAjustes((perfil.conectado ? "Conectada" : "Opcional: só preenche o nome e o e-mail do perfil.").localized)
            }
            LabeledContent {
                Button("Excluir o perfil…".localized, role: .destructive) { excluindo = true }
            } label: {
                ExplicacaoNosAjustes("Tira deste Mac o perfil e as conversas pessoais.".localized)
            }
        }
    }

    // MARK: - Mudanças

    private func guardar() {
        guard nome != perfil.nome || email != perfil.email else { return }
        perfil.salvarDados(nome: nome, email: email)
        // Em branco não vale: o campo volta a mostrar o que ficou.
        nome = perfil.nome
        email = perfil.email
    }

    private func escolherFoto() {
        let painel = NSOpenPanel()
        painel.title = "Escolher a foto do perfil".localized
        painel.allowedContentTypes = [.image]
        painel.begin { resposta in
            guard resposta == .OK, let url = painel.url else { return }
            Task { @MainActor in perfil.escolherAvatar(url) }
        }
    }

    private func excluir() {
        ocupado = true
        Task {
            defer { ocupado = false }
            do { try await aoExcluirConta() } catch { avisos.erro(error.localizedDescription) }
        }
    }
}

extension View {
    /// O formulário do sistema dentro de uma página do app, da largura de ler.
    func formularioDaPagina() -> some View {
        formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .contentMargins(.horizontal, 0, for: .scrollContent)
            .scrollIndicators(.never)
            // O formulário do sistema recua os cartões: sem isto, eles ficam fora da linha do título.
            .padding(.horizontal, -24)
    }
}

extension CGFloat {
    /// Página que é um formulário: larga demais, o rótulo e o botão da mesma linha se perdem um do outro.
    static let formulario: CGFloat = 780
}

extension EquipeDisponivel {
    /// "Administrador · 3 membros". Sem saber quantos são, só o papel.
    var papelEMembros: String {
        quantidadeDeMembros > 0 ? "\(papel.localized) · \(resumoDeMembros)" : papel.localized
    }
}
