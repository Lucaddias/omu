import SwiftUI

/// As contas de onde o Ōmu traz reuniões. Cada uma se liga pelo navegador, e desligar apaga a credencial.
struct ConexoesNosAjustes: View {
    let ambiente: AmbienteDoMac
    /// Reuniões do Granola marcadas para importar.
    @State private var marcadas: Set<String> = []

    var body: some View {
        PaginaDosAjustes {
            if let granola = ambiente.granola, let agenda = ambiente.googleCalendar {
                doGranola(granola)
                doCalendario(agenda)
            } else {
                Section { ExplicacaoNosAjustes("As conexões aparecem quando a biblioteca abrir.".localized) }
            }
        }
    }

    // MARK: - Google Calendar

    private func doCalendario(_ agenda: GoogleCalendarViewModel) -> some View {
        Section {
            switch agenda.estado {
            case .desconectado:
                LinhaDeConexao(nome: "Google Calendar", oQueTraz: "As reuniões das próximas 24 horas, com título e participantes, prontas para gravar.".localized) {
                    Button("Conectar…".localized) { conectar(agenda) }
                        .disabled(!CredenciaisGoogle.estaConfigurado || ambiente.biblioteca == nil)
                }
                if !CredenciaisGoogle.estaConfigurado {
                    ExplicacaoNosAjustes("Esta versão do app foi feita sem a credencial do Google.".localized, tom: OmuTema.aviso)
                }
            case .conectando:
                LinhaDeConexao(nome: "Google Calendar", oQueTraz: "Autorize no navegador e volte ao Ōmu.".localized) { ProgressView().controlSize(.small) }
            case let .falhou(motivo):
                LinhaDeConexao(nome: "Google Calendar", oQueTraz: motivo.localized, falhou: true) {
                    Button("Tentar de novo".localized) { conectar(agenda) }
                }
            case let .conectado(conta):
                LinhaDeConexao(nome: "Google Calendar", oQueTraz: conta.email) {
                    Button("Desconectar".localized) { Task { await agenda.desconectar() } }
                }
                LabeledContent {
                    Button("Atualizar".localized) { Task { await agenda.recarregar() } }.disabled(agenda.carregandoReunioes)
                } label: {
                    Text(quantas(agenda.reunioesPendentes.count))
                    ExplicacaoNosAjustes("Aparecem no alto da lista de conversas.".localized)
                }
                if let falha = agenda.falhaDeImportacao { ExplicacaoNosAjustes(falha.localized, tom: OmuTema.perigo) }
            }
        }
    }

    private func conectar(_ agenda: GoogleCalendarViewModel) {
        guard let biblioteca = ambiente.biblioteca else { return }
        Task { await agenda.conectar(biblioteca: biblioteca) }
    }

    private func quantas(_ reunioes: Int) -> String {
        switch reunioes {
        case 0: "Nenhuma reunião nas próximas 24 horas".localized
        case 1: "1 reunião nas próximas 24 horas".localized
        default: "%d reuniões nas próximas 24 horas".localized(reunioes)
        }
    }

    // MARK: - Granola

    private func doGranola(_ granola: GranolaViewModel) -> some View {
        Section {
            switch granola.estado {
            case .desconectado:
                LinhaDeConexao(nome: "Granola", oQueTraz: "As reuniões que você já tem lá: notas e resumo sempre, transcrição quando o plano incluir.".localized) {
                    Button("Conectar…".localized) { Task { await granola.conectar() } }
                }
            case .conectando:
                LinhaDeConexao(nome: "Granola", oQueTraz: "Autorize no navegador e volte ao Ōmu.".localized) { ProgressView().controlSize(.small) }
            case let .falhou(motivo):
                LinhaDeConexao(nome: "Granola", oQueTraz: motivo.localized, falhou: true) {
                    Button("Tentar de novo".localized) { Task { await granola.conectar() } }
                }
            case let .conectado(conta):
                LinhaDeConexao(nome: "Granola", oQueTraz: [conta.email, conta.workspace].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " · ")) {
                    Button("Desconectar".localized) {
                        marcadas.removeAll()
                        Task { await granola.desconectar() }
                    }
                }
                reunioes(granola)
            }
        }
    }

    @ViewBuilder
    private func reunioes(_ granola: GranolaViewModel) -> some View {
        if granola.carregandoReunioes {
            HStack { ProgressView().controlSize(.small); Text("Buscando reuniões…".localized) }.foregroundStyle(OmuTema.textoSecundario)
        } else if granola.reunioes.isEmpty {
            LabeledContent("Nenhuma reunião nesta conta".localized) { Button("Atualizar".localized) { Task { await granola.recarregar() } } }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(granola.reunioes.prefix(20)) { reuniao in
                        Toggle(isOn: Binding { marcadas.contains(reuniao.id) } set: { if $0 { marcadas.insert(reuniao.id) } else { marcadas.remove(reuniao.id) } }) {
                            Text(reuniao.titulo).lineLimit(1)
                            ExplicacaoNosAjustes(([FormatadorDeTempo.dia(reuniao.data)] + reuniao.participantesNomes.prefix(3)).joined(separator: " · "))
                        }
                        .toggleStyle(.checkbox)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 220)
            HStack {
                Button("Atualizar".localized) { Task { await granola.recarregar() } }
                Spacer()
                if granola.importando { ProgressView().controlSize(.small) }
                Button(marcadas.count > 1 ? "Importar %d reuniões".localized(marcadas.count) : "Importar".localized) { importar(granola) }
                    .disabled(ambiente.biblioteca == nil || marcadas.isEmpty || granola.importando)
            }
        }
        if let falha = granola.falhaDeImportacao { ExplicacaoNosAjustes(falha.localized, tom: OmuTema.perigo) }
    }

    private func importar(_ granola: GranolaViewModel) {
        guard let biblioteca = ambiente.biblioteca else { return }
        let ids = marcadas
        Task { if await granola.importar(ids, biblioteca: biblioteca) > 0 { marcadas.subtract(ids) } }
    }
}

/// O serviço, o que ele traz (ou de quem é a conta) e o que dá para fazer agora.
private struct LinhaDeConexao<Acao: View>: View {
    let nome: String
    let oQueTraz: String
    var falhou = false
    @ViewBuilder let acao: Acao

    var body: some View {
        LabeledContent {
            acao
        } label: {
            Text(nome).font(OmuTema.Tipo.destaque)
            ExplicacaoNosAjustes(oQueTraz, tom: falhou ? OmuTema.perigo : OmuTema.textoSecundario)
        }
    }
}
