import PapagaioCore
import SwiftUI

/// Uma conversa na lista: título, prévia e quando foi. A situação só aparece
/// quando pede atenção, e aí toma o lugar da prévia.
struct LinhaDaConversaIOS: View {
    let cartao: CartaoDaConversa
    let situacao: SituacaoDaConversa
    let regua: ReguaDeDatas
    /// O grupo em que a linha está, para não repetir o que o título dele diz.
    var grupo: FaixaDeData?
    var pasta: String?
    var aoAgir: (SituacaoDaConversa.Acao) -> Void = { _ in }

    @Environment(\.dynamicTypeSize) private var tamanhoDoTexto

    private var textoEnorme: Bool { tamanhoDoTexto.isAccessibilitySize }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(cartao.titulo)
                .font(.headline)
                .foregroundStyle(OmuIOSTema.texto)
                .lineLimit(textoEnorme ? nil : 2)
                .fixedSize(horizontal: false, vertical: true)

            if situacao.pedeAtencao {
                SituacaoNaLinhaIOS(situacao: situacao, aoAgir: aoAgir)
                    .padding(.top, OmuIOSTema.Espaco.minimo)
            } else if !textoEnorme, let previa = cartao.previa {
                Text(previa)
                    .font(.subheadline)
                    .foregroundStyle(OmuIOSTema.textoSecundario)
                    .lineLimit(2)
                    .padding(.top, 3)
            }

            MetadadosDaConversaIOS(
                quando: regua.quando(cartao.criadoEm, no: grupo),
                duracao: FormatadorDeTempoIOS.duracao(cartao.duracao),
                pasta: pasta
            )
            .padding(.top, OmuIOSTema.Espaco.curto)
        }
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(cartao.titulo)
        .accessibilityValue(valorFalado)
        .accessibilityCustomContent("Prévia", cartao.previa ?? "")
        .accessibilityActions {
            // A linha inteira já é um link: o botão de dentro some para o
            // VoiceOver e volta aqui, como ação.
            if let acao = situacao.acaoNaLinha {
                Button(acao.titulo) { aoAgir(acao) }
            }
        }
    }

    /// Dia, duração, pasta e, por fim, a situação.
    var valorFalado: String {
        [
            regua.quandoFalado(cartao.criadoEm),
            FormatadorDeTempoIOS.falado(cartao.duracao),
            pasta.map { "pasta \($0)" },
            situacao.pedeAtencao ? situacao.motivoCurto : nil,
        ]
        .compactMap { $0 }.joined(separator: ", ")
    }
}

/// "21:47 · 1 min 36 s · Time". Em texto de acessibilidade, uma linha para
/// cada coisa.
struct MetadadosDaConversaIOS: View {
    let quando: String
    let duracao: String?
    let pasta: String?

    @Environment(\.dynamicTypeSize) private var tamanhoDoTexto

    var body: some View {
        Group {
            if tamanhoDoTexto.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 2) {
                    Text(quando)
                    if let duracao { Text(duracao) }
                    if let pasta { Text("\(Image(systemName: "folder")) \(pasta)") }
                }
            } else {
                texto.lineLimit(1)
            }
        }
        .font(.system(.footnote, design: .rounded))
        .monospacedDigit()
        .imageScale(.small)
        .foregroundStyle(OmuIOSTema.textoSecundario)
    }

    private var texto: Text {
        let tempo = [quando, duracao].compactMap { $0 }.joined(separator: " · ")
        guard let pasta else { return Text(tempo) }
        return Text("\(tempo)  \(Image(systemName: "folder")) \(pasta)")
    }
}

/// Em que pé está, numa linha. Falha traz o motivo e o botão que resolve.
struct SituacaoNaLinhaIOS: View {
    let situacao: SituacaoDaConversa
    let aoAgir: (SituacaoDaConversa.Acao) -> Void

    var body: some View {
        if let acao = situacao.acaoNaLinha {
            // Lado a lado quando cabe; em tela estreita ou texto grande, o
            // botão desce.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: OmuIOSTema.Espaco.curto) {
                    motivo.lineLimit(1)
                    Spacer(minLength: OmuIOSTema.Espaco.curto)
                    botao(acao)
                }
                VStack(alignment: .leading, spacing: OmuIOSTema.Espaco.curto) {
                    motivo
                    botao(acao)
                }
            }
        } else {
            motivo
        }
    }

    private var motivo: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if case .trabalhando(.naFila) = situacao {
                Image(systemName: situacao.simbolo)
            } else if situacao.estaTrabalhando {
                // Sobre um símbolo invisível, que tem a linha de base do texto.
                Image(systemName: "circle").hidden().overlay {
                    ProgressView().controlSize(.mini).tint(OmuIOSTema.destaqueEscuro)
                }
            } else {
                Image(systemName: situacao.simbolo)
            }
            Text(situacao.motivoCurto)
                .foregroundStyle(situacao.falhou ? OmuIOSTema.texto : OmuIOSTema.textoSecundario)
        }
        .font(.subheadline)
        .imageScale(.small)
        .foregroundStyle(situacao.falhou ? OmuIOSTema.perigo : OmuIOSTema.destaqueEscuro)
    }

    private func botao(_ acao: SituacaoDaConversa.Acao) -> some View {
        Button(acao.titulo) { aoAgir(acao) }
            .buttonStyle(EstiloDeBotaoNaLinha())
    }
}

/// Botão dentro de uma linha: a pílula é baixa, mas o alvo tem 44 pt.
struct EstiloDeBotaoNaLinha: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(OmuIOSTema.destaqueEscuro)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(OmuIOSTema.destaqueSuave, in: Capsule())
            .opacity(configuration.isPressed ? 0.65 : 1)
            .contentShape(Rectangle().inset(by: -6))
            .animation(OmuIOSTema.Movimento.rapido, value: configuration.isPressed)
    }
}

extension SituacaoDaConversa {
    var falhou: Bool {
        if case .falhou = self { true } else { false }
    }

    /// Só quem falhou ganha botão na lista: a linha toda já é um link, e dois
    /// alvos no mesmo lugar só valem a pena quando a pessoa precisa agir.
    var acaoNaLinha: Acao? { falhou ? acao : nil }

    /// O que cabe numa linha. A explicação inteira está na conversa.
    var motivoCurto: String {
        guard case let .falhou(falha) = self else { return titulo }
        return switch falha {
        case .semPermissaoDeFala: "Falta permissão para transcrever"
        case .idiomaIndisponivel: "O iPhone não reconhece este idioma"
        case .faltaModelo: "Falta baixar o Whisper"
        case .audioAusente: "O áudio não está neste aparelho"
        case .resumo: "O resumo não saiu"
        case .outra: "A transcrição não saiu"
        }
    }
}
