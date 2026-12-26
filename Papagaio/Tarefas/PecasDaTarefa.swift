import PapagaioCore
import SwiftUI

/// O círculo que diz em que pé está a tarefa. Um clique conclui ou reabre.
struct CirculoDaTarefa: View {
    let tarefa: TarefaDaConversa
    let aoAlternar: () -> Void

    var body: some View {
        Button(action: aoAlternar) {
            Image(systemName: tarefa.status.simbolo)
                .font(.system(size: 16, weight: .medium))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(tarefa.atrasada ? OmuTema.perigo : tarefa.status.cor)
                .frame(width: 24, height: 24)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(tarefa.status == .concluida ? "Reabrir".localized : "Concluir".localized)
        .accessibilityLabel(tarefa.titulo)
        .accessibilityValue(tarefa.atrasada ? "Atrasada".localized : tarefa.status.titulo)
    }
}

/// De quem é, para quando e se é urgente. Só o que alguém preencheu.
struct DetalhesDaTarefa: View {
    let tarefa: TarefaDaConversa
    /// Numa coluna estreita ficam o rosto e a bandeira, sem os nomes deles.
    var compacto = false

    private var andando: Bool { tarefa.status == .emAndamento && !compacto }

    var body: some View {
        HStack(spacing: compacto ? OmuTema.Espaco.curto : OmuTema.Espaco.medio) {
            if andando { Text(tarefa.status.titulo) }
            if let responsavel = tarefa.responsavelValido {
                HStack(spacing: 5) {
                    AvatarDePessoa(nome: responsavel, diametro: 18, anel: .clear)
                    if !compacto { Text(responsavel).lineLimit(1) }
                }
            }
            if let prazo = tarefa.prazo {
                Label(Self.texto(do: prazo, concluida: tarefa.status == .concluida, compacto: compacto), systemImage: "calendar")
                    .foregroundStyle(cor(do: prazo))
                    .lineLimit(1)
            }
            if tarefa.prioridade == .alta, tarefa.status != .concluida {
                Label { if !compacto { Text("Alta".localized) } } icon: { Image(systemName: "flag.fill") }
                    .foregroundStyle(OmuTema.perigo)
                    .help("Prioridade alta".localized)
                    .accessibilityLabel("Prioridade alta".localized)
            }
        }
        .labelStyle(EtiquetaMiuda())
        .font(OmuTema.Tipo.nota)
        .foregroundStyle(OmuTema.textoSecundario)
    }

    var vazio: Bool { !andando && tarefa.responsavelValido == nil && tarefa.prazo == nil && tarefa.prioridade != .alta }

    /// "Hoje", "Venceu ontem", "2 de jan.". Numa coluna estreita, o vermelho já diz que venceu: "Há 2 dias".
    static func texto(do prazo: Date, concluida: Bool, compacto: Bool = false, hoje: Date = .now) -> String {
        let calendario = Calendar.current
        let dias = calendario.dateComponents([.day], from: calendario.startOfDay(for: hoje), to: calendario.startOfDay(for: prazo)).day ?? 0
        let mesmoAno = calendario.isDate(prazo, equalTo: hoje, toGranularity: .year)
        let formato = Date.FormatStyle.dateTime.day().month(.abbreviated)
        let dia = prazo.formatted((mesmoAno ? formato : formato.year()).locale(FormatadorDeTempo.locale))
        if concluida { return dia }
        return switch dias {
        case 0: "Hoje".localized
        case 1: "Amanhã".localized
        case -1: compacto ? "Ontem".localized : "Venceu ontem".localized
        case ..<(-1): (compacto ? "Há %d dias" : "Venceu há %d dias").localized(-dias)
        default: dia
        }
    }

    private func cor(do prazo: Date) -> Color {
        if tarefa.status == .concluida { return OmuTema.textoSecundario }
        if tarefa.atrasada { return OmuTema.perigo }
        return RegraDePrazoDaTarefa.prazoEstaPerto(prazo) ? OmuTema.aviso : OmuTema.textoSecundario
    }
}

private struct EtiquetaMiuda: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
    }
}

/// O que dá para fazer com uma tarefa no botão direito, no quadro e na conversa.
struct MenuDaTarefa: View {
    let tarefa: TarefaDaConversa
    let aoEditar: () -> Void
    let aoMover: (StatusDaTarefa) -> Void
    let aoExcluir: () -> Void

    var body: some View {
        Button("Editar…".localized, systemImage: "pencil", action: aoEditar)
        Picker("Andamento".localized, selection: Binding { tarefa.status } set: { aoMover($0) }) {
            ForEach(StatusDaTarefa.allCases, id: \.self) { status in
                Label(status.titulo, systemImage: status.simbolo).tag(status)
            }
        }
        .pickerStyle(.inline)
        Button("Apagar".localized, systemImage: "trash", role: .destructive, action: aoExcluir)
    }
}

/// A folha para escrever ou acertar uma tarefa.
struct EditorDeTarefa: View {
    @Bindable var rascunho: RascunhoDeTarefa
    /// Para escolher onde a tarefa fica. Vazio: a conversa já é uma só.
    var conversas: [(id: ArquivoID, titulo: String)] = []
    var responsaveis: [ResponsavelDaTarefa] = []
    let aoGuardar: () -> Void
    var aoExcluir: (() -> Void)?

    @Environment(\.dismiss) private var fechar

    private var incompleto: Bool {
        rascunho.titulo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (!conversas.isEmpty && rascunho.conversa == nil)
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField("Tarefa".localized, text: $rascunho.titulo, prompt: Text("O que precisa ser feito".localized), axis: .vertical)
                        .lineLimit(1...3)
                    TextField("Descrição".localized, text: $rascunho.descricao, prompt: Text("Opcional".localized), axis: .vertical)
                        .lineLimit(2...6)
                    if !conversas.isEmpty {
                        Picker("Conversa".localized, selection: $rascunho.conversa) {
                            ForEach(conversas, id: \.id) { Text($0.titulo).tag(Optional($0.id)) }
                        }
                        .disabled(rascunho.original != nil)
                    }
                }
                Section {
                    LabeledContent("Responsável".localized) {
                        HStack(spacing: 4) {
                            TextField("Responsável".localized, text: $rascunho.responsavel, prompt: Text("Ninguém ainda".localized))
                                .labelsHidden()
                            if !responsaveis.isEmpty {
                                Menu {
                                    ForEach(responsaveis) { pessoa in Button(pessoa.nome) { rascunho.responsavel = pessoa.nome } }
                                } label: {
                                    Image(systemName: "person.crop.circle.badge.plus")
                                }
                                .menuStyle(.button)
                                .buttonStyle(.plain)
                                .menuIndicator(.hidden)
                                .fixedSize()
                                .help("Escolher alguém da equipe".localized)
                            }
                        }
                    }
                    Toggle("Tem prazo".localized, isOn: Binding { rascunho.prazo != nil } set: { rascunho.prazo = $0 ? RascunhoDeTarefa.prazoSugerido : nil })
                    if rascunho.prazo != nil {
                        DatePicker(
                            "Prazo".localized, selection: Binding { rascunho.prazo ?? .now } set: { rascunho.prazo = $0 },
                            displayedComponents: .date
                        )
                        if rascunho.vaiSubirParaAlta {
                            ExplicacaoNosAjustes("Com o prazo perto, ela entra como prioridade alta.".localized, tom: OmuTema.aviso)
                        }
                    }
                    Picker("Prioridade".localized, selection: $rascunho.prioridade) {
                        ForEach(PrioridadeDaTarefa.allCases, id: \.self) { Text($0.titulo).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Picker("Andamento".localized, selection: $rascunho.status) {
                        ForEach(StatusDaTarefa.allCases, id: \.self) { Text($0.titulo).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            HStack {
                if let aoExcluir { Button("Apagar".localized, role: .destructive, action: aoExcluir) }
                Spacer()
                Button("Cancelar".localized, role: .cancel) { fechar() }.keyboardShortcut(.cancelAction)
                Button("Salvar".localized, action: aoGuardar).keyboardShortcut(.defaultAction).disabled(incompleto)
            }
            .controlSize(.large)
            .padding(OmuTema.Espaco.largo)
        }
        .tint(OmuTema.destaqueEscuro)
        .frame(width: 500)
        .fixedSize(horizontal: false, vertical: true)
        .background(OmuTema.fundo)
    }
}
