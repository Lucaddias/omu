import SwiftUI

/// As próximas reuniões do Calendar no alto da lista: gravar uma delas já traz título e participantes.
struct ReunioesNaLista: View {
    let reunioes: [ReuniaoPendenteCalendar]
    var podeGravar: Bool = true
    let aoGravar: (ReuniaoPendenteCalendar) -> Void
    let aoImportar: (ReuniaoPendenteCalendar) -> Void
    let aoIgnorar: (ReuniaoPendenteCalendar) -> Void

    var body: some View {
        Section {
            ForEach(reunioes) { reuniao in
                Linha(reuniao: reuniao, podeGravar: podeGravar, aoGravar: { aoGravar(reuniao) }) { acoes(reuniao) }
                    .listRowSeparator(.hidden)
                    .selectionDisabled()
                    .contextMenu {
                        Button("Gravar".localized, systemImage: "mic") { aoGravar(reuniao) }
                            .disabled(!podeGravar)
                        acoes(reuniao)
                    }
            }
        } header: {
            TituloDeGrupo("Próximas reuniões".localized)
        }
    }

    @ViewBuilder
    private func acoes(_ reuniao: ReuniaoPendenteCalendar) -> some View {
        Button("Usar um áudio que já tenho…".localized, systemImage: "square.and.arrow.down") { aoImportar(reuniao) }
        Divider()
        Button("Ignorar esta reunião".localized, systemImage: "eye.slash") { aoIgnorar(reuniao) }
    }

    private struct Linha<Acoes: View>: View {
        let reuniao: ReuniaoPendenteCalendar
        let podeGravar: Bool
        let aoGravar: () -> Void
        @ViewBuilder let acoes: Acoes
        @State private var comPonteiro = false

        private var agora: Bool { reuniao.status == .emAndamento }

        var body: some View {
            HStack(alignment: .top, spacing: OmuTema.Espaco.curto) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(reuniao.titulo)
                        .font(OmuTema.Tipo.destaque)
                        .foregroundStyle(OmuTema.texto)
                        .lineLimit(2)
                    Text(detalhes)
                        .font(OmuTema.Tipo.nota)
                        .foregroundStyle(agora ? OmuTema.destaqueEscuro : OmuTema.textoSecundario)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Menu("Mais opções da reunião".localized, systemImage: "ellipsis") { acoes }
                    .labelStyle(.iconOnly)
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .frame(width: 20, height: 26)
                    .foregroundStyle(OmuTema.textoSecundario)
                    .opacity(comPonteiro ? 1 : 0)
                Button("Gravar".localized, action: aoGravar)
                    .buttonStyle(EstiloDeBotaoNaLinha())
                    .disabled(!podeGravar)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .contentShape(.rect)
            .onHover { comPonteiro = $0 }
        }

        private var detalhes: String {
            let pessoas = reuniao.participantes.count
            guard pessoas > 0, !agora else { return reuniao.quando() }
            return "\(reuniao.quando()) · \(pessoas == 1 ? "1 participante".localized : "%d participantes".localized(pessoas))"
        }
    }
}

extension ReuniaoPendenteCalendar {
    /// A lista cobre 24 horas e passa da meia-noite: sem o dia, "09:00" de amanhã parece ser de hoje.
    func quando(agora: Date = .now, calendario: Calendar = .current) -> String {
        let hora = FormatadorDeTempo.hora(dataHora)
        if agora >= dataHora, agora < dataHora.addingTimeInterval(3_600) { return "Agora, desde %@".localized(hora) }
        if calendario.isDate(dataHora, inSameDayAs: agora) { return hora }
        return dataHora > agora ? "Amanhã, %@".localized(hora) : "Ontem, %@".localized(hora)
    }
}
