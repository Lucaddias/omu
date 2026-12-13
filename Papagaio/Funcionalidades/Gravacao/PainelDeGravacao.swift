import SwiftUI

struct PainelDeGravacao: View {
    let waveform: [Float]
    let waveformSistema: [Float]
    let tempoDeGravacao: TimeInterval
    let pausado: Bool
    let aoPausar: () async -> Void
    let aoContinuar: () async -> Void
    let aoFinalizar: () async -> Void
    let aoCancelar: () async -> Void


    /// Numa janela estreita os três botões espremiam a waveform até ela sumir e
    /// os rótulos hifenizarem. `ViewThatFits` tenta a linha única e, quando não
    /// cabe, empilha: medidor em cima, controles embaixo em largura cheia.
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: PapagaioTema.Espaco.largo) {
                medidor
                medidores
                controles
            }

            VStack(alignment: .leading, spacing: PapagaioTema.Espaco.medio) {
                HStack(spacing: PapagaioTema.Espaco.medio) {
                    medidor
                    medidores
                }

                controles
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(PapagaioTema.Espaco.largo)
        .cartaoPapagaio()
        .accessibilityElement(children: .contain)
    }

    private var medidores: some View {
        VStack(spacing: 5) {
            medidorDeCanal("Microfone".localized, icone: "mic.fill", amostras: waveform)
            medidorDeCanal("Áudio do sistema".localized, icone: "speaker.wave.2.fill", amostras: waveformSistema)
        }
        .frame(minWidth: 190, maxWidth: .infinity)
    }

    private func medidorDeCanal(_ titulo: String, icone: String, amostras: [Float]) -> some View {
        HStack(spacing: PapagaioTema.Espaco.curto) {
            Label(titulo, systemImage: icone)
                .font(.caption.weight(.medium))
                .foregroundStyle(PapagaioTema.textoSecundario)
                .lineLimit(1)
                    .minimumScaleFactor(0.82)
                .fixedSize(horizontal: true, vertical: false)
                .frame(width: 130, alignment: .leading)
            Waveform(amostras: amostras, ativo: !pausado)
                .frame(height: 20)
        }
    }

    private var medidor: some View {
        HStack(spacing: PapagaioTema.Espaco.medio) {
            Image(systemName: pausado ? "pause.fill" : "mic.fill")
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(PapagaioTema.destaqueEscuro)
                .frame(width: 56, height: 56)
                .background(PapagaioTema.destaqueSuave, in: Circle())

            Text(tempoDeGravacao.comoCronometro)
                .font(.system(.title3, design: .monospaced).weight(.semibold))
                .foregroundStyle(PapagaioTema.texto)
                .monospacedDigit()
                .frame(width: 72, alignment: .leading)

            botaoDeAjuda
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    /// O que era título e subtítulo da página cabe aqui.
    ///
    /// Durante a captura, "Gravações — grave, transcreva e revise suas
    /// conversas" descrevia a tela para quem já está com o microfone ligado, e
    /// empurrava o painel para baixo. Atrás do "i", a frase continua para quem
    /// nunca gravou.
    private var botaoDeAjuda: some View {
        BotaoDeAjudaPapagaio(
            texto: "Grave, transcreva e revise suas conversas. A prévia mostra o microfone ao vivo quando o reconhecimento local está disponível. Ao finalizar, o Mac transcreve os canais gravados.".localized,
            ajuda: "Sobre a gravação".localized,
            largura: 300
        )
    }

    private var controles: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: PapagaioTema.Espaco.curto) {
                botoes
            }

            VStack(spacing: PapagaioTema.Espaco.curto) {
                botoes
            }
        }
    }

    private var botoes: some View {
        Group {
            Button(pausado ? "Continuar".localized : "Pausar".localized, systemImage: pausado ? "play.fill" : "pause.fill") {
                Task {
                    if pausado {
                        await aoContinuar()
                    } else {
                        await aoPausar()
                    }
                }
            }
            .buttonStyle(BotaoDeContornoPapagaio())

            Button("Finalizar".localized, systemImage: "stop.fill") {
                Task { await aoFinalizar() }
            }
            .buttonStyle(BotaoPrincipalPapagaio())

            Button("Cancelar".localized, systemImage: "xmark") {
                Task { await aoCancelar() }
            }
            .buttonStyle(BotaoDeContornoPapagaio())
            .foregroundStyle(PapagaioTema.perigo)
        }
    }

}

struct AvisosDaGravacao: View {
    let avisos: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: PapagaioTema.Espaco.curto) {
            ForEach(avisos, id: \.self) { aviso in
                Label(aviso.localized, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(PapagaioTema.aviso)
            }
        }
        .padding(PapagaioTema.Espaco.largo)
        .background(PapagaioTema.aviso.opacity(0.09), in: RoundedRectangle(cornerRadius: PapagaioTema.raioDeControle, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: PapagaioTema.raioDeControle, style: .continuous)
                .stroke(PapagaioTema.aviso.opacity(0.36), lineWidth: 1)
        }
    }
}


/// A falha de captura/importação fazia parte do texto de estado da tela
/// anterior. Mantê-la visível evita transformar um erro operacional em um
/// cartão silencioso depois do redesign.
struct FalhaDaGravacao: View {
    let mensagem: String

    var body: some View {
        Label(mensagem.localized, systemImage: "xmark.octagon.fill")
            .font(.callout)
            .foregroundStyle(PapagaioTema.perigo)
            .padding(PapagaioTema.Espaco.largo)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                PapagaioTema.perigo.opacity(0.09),
                in: RoundedRectangle(cornerRadius: PapagaioTema.raioDeControle, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: PapagaioTema.raioDeControle, style: .continuous)
                    .stroke(PapagaioTema.perigo.opacity(0.32), lineWidth: 1)
            }
            .accessibilityElement(children: .combine)
    }
}
