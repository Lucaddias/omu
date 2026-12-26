import SwiftUI

/// O balão do sino: o que aconteceu enquanto a pessoa não olhava, e o que está acontecendo agora.
struct ListaDeNotificacoesDoApp: View {
    let notificacoes: [NotificacaoDoApp]
    let processandoBiblioteca: Bool
    let gravando: Bool
    let aoLimpar: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Notificações".localized)
                    .font(OmuTema.Tipo.secao)
                    .foregroundStyle(OmuTema.texto)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if !notificacoes.isEmpty {
                    Button("Limpar".localized, action: aoLimpar)
                        .buttonStyle(.plain)
                        .font(OmuTema.Tipo.apoio.weight(.semibold))
                        .foregroundStyle(OmuTema.destaqueEscuro)
                }
            }
            .padding(OmuTema.Espaco.largo)

            if gravando { LinhaDoAviso(simbolo: "mic.fill", cor: OmuTema.gravar, titulo: "Gravando".localized, mensagem: "A conversa entra na lista quando você concluir.".localized) }
            if processandoBiblioteca { LinhaDoAviso(simbolo: "waveform", cor: OmuTema.destaqueEscuro, titulo: "Transcrevendo".localized, mensagem: "O aviso chega aqui quando o texto ficar pronto.".localized) }

            if notificacoes.isEmpty {
                if !gravando, !processandoBiblioteca {
                    EstadoVazio(
                        titulo: "Nada por aqui".localized,
                        mensagem: "Os avisos de transcrição, resumo e reuniões aparecem neste balão.".localized, simbolo: "bell"
                    )
                    .frame(maxWidth: .infinity)
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(notificacoes) { aviso in
                            LinhaDoAviso(
                                simbolo: aviso.simbolo, cor: aviso.cor, titulo: aviso.titulo.localized,
                                mensagem: aviso.mensagem.localized, quando: aviso.data, nova: !aviso.lida
                            )
                        }
                    }
                    .padding(.bottom, OmuTema.Espaco.curto)
                }
                .frame(maxHeight: 340)
            }
        }
        .frame(width: 340, alignment: .leading)
        .background(OmuTema.fundo.ignoresSafeArea())
    }
}

private struct LinhaDoAviso: View {
    let simbolo: String
    let cor: Color
    let titulo: String
    let mensagem: String
    var quando: Date?
    var nova = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: OmuTema.Espaco.medio) {
            Image(systemName: simbolo)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(cor)
                .frame(width: 18)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(titulo).font(OmuTema.Tipo.destaque).foregroundStyle(OmuTema.texto)
                    if nova { Circle().fill(OmuTema.gravar).frame(width: 6, height: 6).accessibilityLabel("Não lida".localized) }
                }
                Text(mensagem).font(OmuTema.Tipo.apoio).foregroundStyle(OmuTema.textoSecundario)
                if let quando {
                    Text(FormatadorDeTempo.dataComHora(quando)).font(OmuTema.Tipo.nota).foregroundStyle(OmuTema.textoSecundario)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, OmuTema.Espaco.largo)
        .padding(.vertical, 9)
        .accessibilityElement(children: .combine)
    }
}

private extension NotificacaoDoApp {
    var cor: Color {
        switch tipo {
        case .sucesso: OmuTema.sucesso
        case .aviso: OmuTema.aviso
        case .erro: OmuTema.perigo
        }
    }
}
