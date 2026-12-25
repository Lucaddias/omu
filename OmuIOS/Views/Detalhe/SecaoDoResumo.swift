import PapagaioCore
import SwiftUI

/// O que ficou da conversa. Texto corrido sobre o fundo, separado por títulos
/// e espaço: quem lê não precisa de caixas.
struct SecaoDoResumo: View {
    let modelo: ModeloDoDetalhe

    var body: some View {
        Group {
            if modelo.carga == .carregando {
                Esqueleto(linhas: 6)
            } else if let resumo = modelo.conversa?.resumo {
                VStack(alignment: .leading, spacing: OmuIOSTema.Espaco.amplo) {
                    if modelo.situacao.pedeAtencao { SituacaoNaSecao(modelo: modelo) }
                    visaoGeral(resumo)
                    if !resumo.proximosPassos.isEmpty { proximosPassos(resumo) }
                    if !resumo.temas.isEmpty { temas(resumo) }
                    if !resumo.citacoes.isEmpty { citacoes(resumo) }
                }
            } else if modelo.situacao == .semResumo || modelo.situacao == .pronta {
                ConviteParaResumir(modelo: modelo)
            } else {
                SituacaoNaSecao(modelo: modelo)
            }
        }
        .paginaDoDetalhe()
    }

    private func texto(_ texto: String, em lugar: OcorrenciaIOS.Lugar) -> Text {
        Text(TextoMarcado.montar(
            texto, faixas: modelo.busca.faixas[lugar] ?? [], atual: modelo.busca.faixaAtual(em: lugar)
        ))
    }

    private func bloco(_ titulo: String, @ViewBuilder conteudo: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: OmuIOSTema.Espaco.medio) {
            Text(titulo)
                .font(.title3.weight(.semibold))
                .foregroundStyle(OmuIOSTema.texto)
                .accessibilityAddTraits(.isHeader)
            conteudo()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func visaoGeral(_ resumo: Resumo) -> some View {
        texto(resumo.visaoGeral, em: .visaoGeral)
            .font(.body)
            .lineSpacing(6)
            .foregroundStyle(OmuIOSTema.texto)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .id(OcorrenciaIOS.Lugar.visaoGeral)
    }

    private func proximosPassos(_ resumo: Resumo) -> some View {
        bloco("Próximos passos") {
            ForEach(Array(resumo.proximosPassos.enumerated()), id: \.offset) { indice, passo in
                HStack(alignment: .firstTextBaseline, spacing: OmuIOSTema.Espaco.medio) {
                    Image(systemName: "arrow.right")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(OmuIOSTema.destaqueEscuro)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        texto(passo.descricao, em: .passo(indice))
                            .font(.body)
                            .lineSpacing(3)
                            .foregroundStyle(OmuIOSTema.texto)
                        if let responsavel = passo.responsavel, !responsavel.isEmpty {
                            texto(responsavel, em: .responsavel(indice))
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(OmuIOSTema.textoSecundario)
                                .accessibilityLabel("Responsável: \(responsavel)")
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                .id(OcorrenciaIOS.Lugar.passo(indice))
            }
        }
    }

    private func temas(_ resumo: Resumo) -> some View {
        bloco("Temas") {
            ForEach(Array(resumo.temas.enumerated()), id: \.offset) { indice, tema in
                VStack(alignment: .leading, spacing: 2) {
                    texto(tema.titulo, em: .tema(indice))
                        .font(.body.weight(.semibold))
                        .foregroundStyle(OmuIOSTema.texto)
                    texto(tema.detalhe, em: .detalheDoTema(indice))
                        .font(.body)
                        .lineSpacing(4)
                        .foregroundStyle(OmuIOSTema.textoSecundario)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
                .id(OcorrenciaIOS.Lugar.tema(indice))
            }
        }
    }

    private func citacoes(_ resumo: Resumo) -> some View {
        bloco("Citações") {
            ForEach(Array(resumo.citacoes.enumerated()), id: \.offset) { indice, citacao in
                LinhaDaCitacao(
                    modelo: modelo, citacao: citacao,
                    voz: modelo.transcricao.voz(de: citacao),
                    // As aspas ficam fora: a marca da busca conta os bytes da citação.
                    texto: Text("“\(texto(citacao.texto, em: .citacao(indice)))”")
                )
                .id(OcorrenciaIOS.Lugar.citacao(indice))
            }
        }
    }
}

/// O que foi dito, por quem, e o play naquele instante.
private struct LinhaDaCitacao: View {
    let modelo: ModeloDoDetalhe
    let citacao: Citacao
    let voz: VozDaConversa?
    let texto: Text

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            texto
                .font(.body.italic())
                .lineSpacing(4)
                .foregroundStyle(OmuIOSTema.texto)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: OmuIOSTema.Espaco.curto) {
                if let voz {
                    Text(modelo.vozes.nome(de: voz))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(voz.cor)
                }
                if let inicio = citacao.start { InstanteDoAudio(modelo: modelo, instante: inicio) }
            }
            .frame(minHeight: OmuIOSTema.alvoDeToque)
        }
        .padding(.leading, OmuIOSTema.Espaco.largo)
        .overlay(alignment: .leading) {
            Capsule()
                .fill(voz?.cor ?? OmuIOSTema.borda)
                .frame(width: 3)
                .padding(.bottom, OmuIOSTema.Espaco.medio)
        }
    }
}

/// Um instante do áudio: toca dali. Sem áudio aqui é só texto, porque botão
/// que não faz nada parece defeito.
struct InstanteDoAudio: View {
    let modelo: ModeloDoDetalhe
    let instante: TimeInterval

    var body: some View {
        if modelo.escuta.audio == .pronto {
            Button { modelo.ouvir(de: instante) } label: {
                Label(FormatadorDeTempoIOS.relogio(instante), systemImage: "play.fill")
                    .labelStyle(InstanteCompacto())
                    .foregroundStyle(OmuIOSTema.destaqueEscuro)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(OmuIOSTema.destaqueSuave, in: Capsule())
                    .frame(minHeight: OmuIOSTema.alvoDeToque)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Ouvir em \(FormatadorDeTempoIOS.falado(instante))")
        } else {
            Text(FormatadorDeTempoIOS.relogio(instante))
                .font(.system(.footnote, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(OmuIOSTema.textoSecundario)
                .accessibilityLabel(FormatadorDeTempoIOS.falado(instante))
        }
    }

    private struct InstanteCompacto: LabelStyle {
        func makeBody(configuration: Configuration) -> some View {
            HStack(spacing: 5) {
                configuration.icon.font(.system(size: 9, weight: .bold))
                configuration.title
                    .font(.system(.footnote, design: .rounded, weight: .semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize()
            }
        }
    }
}

/// Sem resumo ainda: o que ele traz, para onde vai o texto e se dá para pedir
/// agora.
private struct ConviteParaResumir: View {
    let modelo: ModeloDoDetalhe

    private var disponibilidade: DisponibilidadeDaNuvemPrivada { NuvemPrivada.disponibilidade }

    var body: some View {
        VStack(alignment: .leading, spacing: OmuIOSTema.Espaco.largo) {
            VStack(alignment: .leading, spacing: OmuIOSTema.Espaco.curto) {
                Text("Esta conversa ainda não tem resumo")
                    .font(.headline)
                    .foregroundStyle(OmuIOSTema.texto)
                Text("Visão geral, próximos passos e temas, a partir da transcrição. O texto vai para a nuvem privada da Apple, sem o áudio.")
                    .font(.subheadline)
                    .foregroundStyle(OmuIOSTema.textoSecundario)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !modelo.podeEditar {
                aviso("Quem resume é a pessoa que gravou.", simbolo: "person.2")
            } else if disponibilidade != .disponivel {
                aviso(disponibilidade.mensagem, simbolo: "icloud.slash")
            } else {
                Button("Resumir conversa", systemImage: "sparkles") { modelo.store.processador.resumir(modelo.id) }
                    .buttonStyle(.omuPrincipal(larguraTotal: true))
                if NuvemPrivada.cota.limiteAtingido { aviso(limite, simbolo: "hourglass") }
            }
        }
        .padding(OmuIOSTema.Espaco.largo)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cartaoOmu()
    }

    private var limite: String {
        guard let volta = NuvemPrivada.cota.reiniciaEm else { return "O limite de hoje acabou." }
        return "O limite de hoje acabou. Volta \(FormatadorDeTempoIOS.dataComHora(volta).lowercased())."
    }

    private func aviso(_ texto: String, simbolo: String) -> some View {
        Label(texto, systemImage: simbolo)
            .font(.footnote.weight(.medium))
            .foregroundStyle(OmuIOSTema.textoSecundario)
            .fixedSize(horizontal: false, vertical: true)
    }
}
