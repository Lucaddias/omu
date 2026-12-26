import SwiftUI

/// Uma equipe: o código que deixa alguém entrar, quem já está e, para quem a criou, as regras e a saída.
struct PaginaDaEquipe: View {
    let equipe: EquipeDisponivel
    let equipes: [EquipeDisponivel]
    let nomeDoPerfil: String
    let sincronizacao: EstadoDaSincronizacaoCloudKit
    let acoes: AcoesDaEquipe
    let avisos: Avisos
    var trocaDeEspacoBloqueada: Bool = false
    let aoTrocar: (EquipeDisponivel) -> Void
    let aoAtualizar: (EquipeDisponivel) -> Void
    let aoSincronizar: () -> Void

    @State private var pessoas: [ParticipanteDaEquipe]?
    @State private var falhaDasPessoas: String?
    /// Uma operação por vez: trocar o código enquanto se remove alguém deixaria as duas pela metade.
    @State private var ocupada = false
    @State private var renomeando: ParticipanteDaEquipe?
    @State private var nome = ""
    @State private var removendo: ParticipanteDaEquipe?
    @State private var trocandoCodigo = false
    @State private var excluindo = false

    var body: some View {
        PaginaDoMac(titulo: equipe.nome, subtitulo: equipe.papelEMembros, rola: false, largura: .formulario) {
            if ocupada { ProgressView().controlSize(.small).padding(.top, 6) }
            if equipes.count > 1 {
                Menu("Trocar de equipe".localized) {
                    ForEach(equipes) { outra in
                        Button(outra.nome) { aoTrocar(outra) }
                            .disabled(outra.id == equipe.id || trocaDeEspacoBloqueada)
                    }
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .buttonStyle(.omuSecundario)
                .disabled(trocaDeEspacoBloqueada)
                .help(
                    trocaDeEspacoBloqueada
                        ? "Finalize a gravação em andamento antes de trocar de espaço.".localized
                        : "Trocar de equipe".localized
                )
            }
        } conteudo: {
            Form {
                codigo
                quemEsta
                if equipe.minha { regras }
                iCloud
                if equipe.minha { saida }
            }
            .formularioDaPagina()
            .disabled(ocupada)
        }
        .tint(OmuTema.destaqueEscuro)
        .task(id: equipe.id) {
            pessoas = nil
            await carregarPessoas()
        }
        .alert("Nome na equipe".localized, isPresented: Binding { renomeando != nil } set: { if !$0 { renomeando = nil } }) {
            TextField("Nome".localized, text: $nome)
            Button("Salvar".localized) { renomear() }
            Button("Cancelar".localized, role: .cancel) { renomeando = nil }
        } message: {
            Text("Todas as pessoas da equipe veem este nome.".localized)
        }
        .confirmationDialog(
            "Tirar %@ da equipe?".localized(removendo?.nome ?? ""),
            isPresented: Binding { removendo != nil } set: { if !$0 { removendo = nil } }
        ) {
            Button("Tirar da equipe".localized, role: .destructive) { remover() }
        } message: {
            Text("A pessoa deixa de ver e de mudar as conversas da equipe.".localized)
        }
        .confirmationDialog("Trocar o código de entrada?".localized, isPresented: $trocandoCodigo) {
            Button("Trocar o código".localized, role: .destructive) { trocarCodigo() }
        } message: {
            Text("O código e o link de agora param de funcionar, e quem já entrou precisa entrar de novo com o novo.".localized)
        }
        .confirmationDialog("Excluir a equipe para todos?".localized, isPresented: $excluindo) {
            Button("Excluir a equipe".localized, role: .destructive) { excluir() }
        } message: {
            Text("As conversas compartilhadas saem do iCloud, deste Mac e dos outros assim que eles se conectarem. Não dá para desfazer.".localized)
        }
    }

    // MARK: - Código

    private var codigo: some View {
        Section {
            if let codigo = equipe.codigoDeEntrada {
                LabeledContent {
                    Button("Copiar".localized) {
                        Plataforma.copiar(codigo)
                        avisos.mostrar("Código copiado".localized, simbolo: "doc.on.doc.fill")
                    }
                    ShareLink(item: "Entre na equipe %@ no Ōmu com o código %@".localized(equipe.nome, codigo)) { Text("Enviar…".localized) }
                } label: {
                    Text(codigo).font(.system(size: 22, weight: .semibold, design: .monospaced)).textSelection(.enabled)
                }
            } else {
                ExplicacaoNosAjustes("Esta equipe é de antes da entrada por código.".localized)
            }
            if equipe.minha {
                if equipe.precisaReconfigurarEntradaPorCodigo {
                    LabeledContent {
                        Button("Criar código".localized) { reativarCodigo() }
                    } label: {
                        ExplicacaoNosAjustes("Convites enviados por e-mail deixam de valer.".localized)
                    }
                } else {
                    Button("Trocar o código…".localized) { trocandoCodigo = true }
                }
            }
        } header: {
            Text("Código de entrada".localized)
        } footer: {
            ExplicacaoNosAjustes("Quem digita este código no Ōmu, no Mac ou no iPhone, passa a ver as conversas da equipe.".localized)
        }
    }

    // MARK: - Pessoas

    private var quemEsta: some View {
        Section {
            if let pessoas {
                ForEach(pessoas) { pessoa in linha(pessoa) }
            } else if let falhaDasPessoas {
                LabeledContent {
                    Button("Tentar de novo".localized) { Task { await carregarPessoas() } }
                } label: {
                    ExplicacaoNosAjustes(falhaDasPessoas.localized, tom: OmuTema.perigo)
                }
            } else {
                HStack { ProgressView().controlSize(.small); Text("Buscando no iCloud…".localized) }
                    .foregroundStyle(OmuTema.textoSecundario)
            }
        } header: {
            HStack {
                Text("Pessoas".localized)
                Spacer()
                if pessoas != nil {
                    Button("Atualizar".localized, systemImage: "arrow.clockwise") { Task { await carregarPessoas() } }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.plain)
                        .foregroundStyle(OmuTema.textoSecundario)
                        .help("Ver quem entrou desde então".localized)
                }
            }
        } footer: {
            if !equipe.minha {
                ExplicacaoNosAjustes("Só quem criou a equipe vê todas as pessoas e muda as regras dela.".localized)
            }
        }
    }

    private func linha(_ pessoa: ParticipanteDaEquipe) -> some View {
        LabeledContent {
            HStack(spacing: OmuTema.Espaco.medio) {
                Text(pessoa.descricaoDaPermissao)
                if equipe.minha || pessoa.eAtual {
                    Menu {
                        Button("Mudar o nome…".localized, systemImage: "pencil") {
                            nome = pessoa.eAtual && !nomeDoPerfil.isEmpty ? nomeDoPerfil : pessoa.nome
                            renomeando = pessoa
                        }
                        if equipe.minha, !pessoa.eProprietario {
                            Picker("Permissão".localized, selection: Binding { pessoa.permissao } set: { mudarPermissao($0, de: pessoa) }) {
                                ForEach(ParticipanteDaEquipe.Permissao.allCases) { Text($0.rawValue.localized).tag($0) }
                            }
                            .pickerStyle(.inline)
                            Button("Tirar da equipe…".localized, systemImage: "person.badge.minus", role: .destructive) { removendo = pessoa }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .accessibilityLabel("Ações de %@".localized(pessoa.nome))
                }
            }
        } label: {
            HStack(spacing: OmuTema.Espaco.medio) {
                AvatarDePessoa(nome: pessoa.nome, diametro: 28, anel: .clear)
                Text(pessoa.eAtual ? "%@ (você)".localized(pessoa.nome) : pessoa.nome)
            }
        }
    }

    // MARK: - Regras e iCloud

    private var regras: some View {
        Section {
            Picker("Quem vê os arquivos".localized, selection: regra(\.visibilidadeDosArquivos)) {
                ForEach(VisibilidadeDosArquivosDaEquipe.allCases) { Text($0.titulo).tag($0) }
            }
            Picker("Arquivos novos".localized, selection: regra(\.recebimentoDeArquivos)) {
                ForEach(RecebimentoDeArquivosDaEquipe.allCases) { Text($0.titulo).tag($0) }
            }
        } header: {
            Text("Arquivos".localized)
        } footer: {
            ExplicacaoNosAjustes("A revisão dos arquivos novos ainda não segura o envio: por enquanto, é um combinado da equipe.".localized)
        }
    }

    private func regra<Valor>(_ caminho: WritableKeyPath<ConfiguracoesDaEquipe, Valor>) -> Binding<Valor> {
        Binding { equipe.configuracoes[keyPath: caminho] } set: { novo in
            var configuracoes = equipe.configuracoes
            configuracoes[keyPath: caminho] = novo
            fazer {
                try await acoes.configurar(configuracoes, equipe)
                var atualizada = equipe
                atualizada.configuracoes = configuracoes
                aoAtualizar(atualizada)
            }
        }
    }

    private var iCloud: some View {
        Section("iCloud") {
            switch sincronizacao {
            case .local: Label("As conversas estão só neste Mac".localized, systemImage: "internaldrive")
            case .enviando: Label("Sincronizando…".localized, systemImage: "arrow.triangle.2.circlepath.icloud")
            case .sincronizado: Label("Em dia".localized, systemImage: "checkmark.icloud").foregroundStyle(OmuTema.sucesso)
            case let .falhou(motivo):
                LabeledContent {
                    Button("Tentar de novo".localized, action: aoSincronizar)
                } label: {
                    ExplicacaoNosAjustes(motivo.localized, tom: OmuTema.perigo)
                }
            }
        }
    }

    private var saida: some View {
        Section {
            LabeledContent {
                Button("Excluir a equipe…".localized, role: .destructive) { excluindo = true }
                    .disabled(trocaDeEspacoBloqueada)
                    .help(
                        trocaDeEspacoBloqueada
                            ? "Finalize a gravação em andamento antes de excluir a equipe.".localized
                            : "Excluir a equipe…".localized
                    )
            } label: {
                ExplicacaoNosAjustes("Apaga as conversas compartilhadas do iCloud e deste Mac, para todos.".localized)
            }
        }
    }

    // MARK: - O que muda no iCloud

    private func fazer(_ operacao: @escaping () async throws -> Void) {
        guard !ocupada else { return }
        ocupada = true
        Task {
            defer { ocupada = false }
            do {
                try await operacao()
            } catch {
                avisos.erro(DiagnosticoDaSincronizacaoCloudKit.mensagem(para: error).localized)
            }
        }
    }

    private func carregarPessoas() async {
        falhaDasPessoas = nil
        do {
            let lidas = try await acoes.pessoas(equipe)
            guard !Task.isCancelled else { return }
            pessoas = lidas
            guard equipe.minha, equipe.quantidadeDeMembros != lidas.count else { return }
            var atualizada = equipe
            atualizada.quantidadeDeMembros = lidas.count
            aoAtualizar(atualizada)
        } catch {
            if !Task.isCancelled { falhaDasPessoas = DiagnosticoDaSincronizacaoCloudKit.mensagem(para: error) }
        }
    }

    private func renomear() {
        let limpo = nome.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let pessoa = renomeando, !limpo.isEmpty else { return }
        fazer {
            try await acoes.renomear(pessoa.id, limpo, equipe)
            await carregarPessoas()
        }
    }

    private func mudarPermissao(_ permissao: ParticipanteDaEquipe.Permissao, de pessoa: ParticipanteDaEquipe) {
        fazer {
            try await acoes.mudarPermissao(pessoa.id, permissao, equipe)
            await carregarPessoas()
        }
    }

    private func remover() {
        guard let pessoa = removendo else { return }
        fazer {
            try await acoes.remover(pessoa.id, equipe)
            await carregarPessoas()
        }
    }

    private func trocarCodigo() {
        fazer {
            aoAtualizar(try await acoes.trocarCodigo(equipe))
            await carregarPessoas()
        }
    }

    private func reativarCodigo() { fazer { aoAtualizar(try await acoes.reativarCodigo(equipe)) } }
    private func excluir() { fazer { try await acoes.excluir(equipe) } }
}
