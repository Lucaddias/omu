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
                VStack(alignment: .leading, spacing: OmuTema.Espaco.amplo) {
                    if modelo.situacao.pedeAtencao { SituacaoNaSecao(modelo: modelo) }
                    visaoGeral(resumo)
                    if !resumo.proximosPassos.isEmpty { proximosPassos(resumo) }
                    if !resumo.temas.isEmpty { temas(resumo) }
                    if !resumo.citacoes.isEmpty { citacoes(resumo) }
                }
                .selecionavelNoMac()
            } else if modelo.situacao == .semResumo || modelo.situacao == .pronta {
                ConviteParaResumir(modelo: modelo)
            } else {
                SituacaoNaSecao(modelo: modelo)
            }
        }
        .paginaDoDetalhe()
    }

    private func texto(_ texto: String, em lugar: OcorrenciaNaConversa.Lugar) -> Text {
        Text(TextoMarcado.montar(
            texto, faixas: modelo.busca.faixas[lugar] ?? [], atual: modelo.busca.faixaAtual(em: lugar)
        ))
    }

    private func bloco(_ titulo: String, @ViewBuilder conteudo: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: OmuTema.Espaco.medio) {
            Text(titulo)
                .font(OmuTema.Tipo.secao)
                .foregroundStyle(OmuTema.texto)
                .accessibilityAddTraits(.isHeader)
            conteudo()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func visaoGeral(_ resumo: Resumo) -> some View {
        texto(resumo.visaoGeral, em: .visaoGeral)
            .font(OmuTema.Tipo.leitura)
            .lineSpacing(6)
            .foregroundStyle(OmuTema.texto)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .id(OcorrenciaNaConversa.Lugar.visaoGeral)
    }

    private func proximosPassos(_ resumo: Resumo) -> some View {
        bloco("Próximos passos".localized) {
            ForEach(Array(resumo.proximosPassos.enumerated()), id: \.offset) { indice, passo in
                HStack(alignment: .firstTextBaseline, spacing: OmuTema.Espaco.medio) {
                    Image(systemName: "arrow.right")
                        .font(OmuTema.Tipo.nota.weight(.bold))
                        .foregroundStyle(OmuTema.destaqueEscuro)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        texto(passo.descricao, em: .passo(indice))
                            .font(OmuTema.Tipo.leitura)
                            .lineSpacing(3)
                            .foregroundStyle(OmuTema.texto)
                        if let responsavel = passo.responsavel, !responsavel.isEmpty {
                            texto(responsavel, em: .responsavel(indice))
                                .font(OmuTema.Tipo.apoio.weight(.medium))
                                .foregroundStyle(OmuTema.textoSecundario)
                                .accessibilityLabel("Responsável: \(responsavel)")
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                .id(OcorrenciaNaConversa.Lugar.passo(indice))
            }
        }
    }

    private func temas(_ resumo: Resumo) -> some View {
        bloco("Temas".localized) {
            ForEach(Array(resumo.temas.enumerated()), id: \.offset) { indice, tema in
                VStack(alignment: .leading, spacing: 2) {
                    texto(tema.titulo, em: .tema(indice))
                        .font(OmuTema.Tipo.leitura.weight(.semibold))
                        .foregroundStyle(OmuTema.texto)
                    texto(tema.detalhe, em: .detalheDoTema(indice))
                        .font(OmuTema.Tipo.leitura)
                        .lineSpacing(4)
                        .foregroundStyle(OmuTema.textoSecundario)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
                .id(OcorrenciaNaConversa.Lugar.tema(indice))
            }
        }
    }

    private func citacoes(_ resumo: Resumo) -> some View {
        bloco("Citações".localized) {
            ForEach(Array(resumo.citacoes.enumerated()), id: \.offset) { indice, citacao in
                LinhaDaCitacao(
                    modelo: modelo, citacao: citacao,
                    voz: modelo.transcricao.voz(de: citacao),
                    // As aspas ficam fora: a marca da busca conta os bytes da citação.
                    texto: Text("“\(texto(citacao.texto, em: .citacao(indice)))”")
                )
                .id(OcorrenciaNaConversa.Lugar.citacao(indice))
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
                .font(OmuTema.Tipo.leitura.italic())
                .lineSpacing(4)
                .foregroundStyle(OmuTema.texto)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: OmuTema.Espaco.curto) {
                if let voz {
                    Text(modelo.vozes.nome(de: voz))
                        .font(OmuTema.Tipo.apoio.weight(.semibold))
                        .foregroundStyle(voz.cor)
                }
                if let inicio = citacao.start { InstanteDoAudio(modelo: modelo, instante: inicio) }
            }
            .frame(minHeight: OmuTema.alvoDeToque)
        }
        .padding(.leading, OmuTema.Espaco.largo)
        .overlay(alignment: .leading) {
            Capsule()
                .fill(voz?.cor ?? OmuTema.borda)
                .frame(width: 3)
                .padding(.bottom, OmuTema.Espaco.medio)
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
                Label(FormatadorDeTempo.relogio(instante), systemImage: "play.fill")
                    .labelStyle(InstanteCompacto())
                    .foregroundStyle(OmuTema.destaqueEscuro)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(OmuTema.destaqueSuave, in: Capsule())
                    .frame(minHeight: OmuTema.alvoDeToque)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Ouvir em \(FormatadorDeTempo.falado(instante))")
        } else {
            Text(FormatadorDeTempo.relogio(instante))
                .font(OmuTema.Tipo.relogio)
                .monospacedDigit()
                .foregroundStyle(OmuTema.textoSecundario)
                .accessibilityLabel(FormatadorDeTempo.falado(instante))
        }
    }

    private struct InstanteCompacto: LabelStyle {
        func makeBody(configuration: Configuration) -> some View {
            HStack(spacing: 5) {
                configuration.icon.font(.system(size: 9, weight: .bold))
                configuration.title
                    .font(OmuTema.Tipo.relogio.weight(.semibold))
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

    var body: some View {
        let oferta = modelo.loja.ofertaDeResumo
        VStack(alignment: .leading, spacing: OmuTema.Espaco.largo) {
            VStack(alignment: .leading, spacing: OmuTema.Espaco.curto) {
                Text("Esta conversa ainda não tem resumo")
                    .font(OmuTema.Tipo.destaque)
                    .foregroundStyle(OmuTema.texto)
                Text(oferta.explicacao)
                    .font(OmuTema.Tipo.apoio)
                    .foregroundStyle(OmuTema.textoSecundario)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !modelo.podeEditar {
                aviso("Quem resume é a pessoa que gravou.".localized, simbolo: "person.2")
            } else if let impedimento = oferta.impedimento {
                aviso(impedimento.texto, simbolo: impedimento.simbolo)
            } else {
                Button("Resumir conversa", systemImage: "sparkles") { modelo.loja.resumir(modelo.id) }
                    .buttonStyle(.omuPrincipal(larguraTotal: true))
                if let ressalva = oferta.ressalva { aviso(ressalva.texto, simbolo: ressalva.simbolo) }
            }
        }
        .padding(OmuTema.Espaco.largo)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cartaoOmu()
    }

    private func aviso(_ texto: String, simbolo: String) -> some View {
        Label(texto, systemImage: simbolo)
            .font(OmuTema.Tipo.nota.weight(.medium))
            .foregroundStyle(OmuTema.textoSecundario)
            .fixedSize(horizontal: false, vertical: true)
    }
}
