import PapagaioCore
import SwiftUI


/// Aviso de pesos ausentes, preservando as garantias de sandbox do seletor de
/// pasta. A mudança visual não pode antecipar o fim do acesso security-scoped.
struct CartaoDeModelos: View {
    let modelos: ModelosViewModel
    let aoEscolherPasta: (URL) -> Void
    let aoUsarPastaDoApp: () -> Void
    @State private var escolhendoPasta = false

    var body: some View {
        VStack(alignment: .leading, spacing: PapagaioTema.Espaco.medio) {
            HStack(alignment: .top, spacing: PapagaioTema.Espaco.medio) {
                Image(systemName: modelos.resultado?.bloqueia == true ? "exclamationmark.triangle.fill" : "arrow.down.circle.fill")
                    .font(.title2)
                    .foregroundStyle(modelos.resultado?.bloqueia == true ? PapagaioTema.perigo : PapagaioTema.destaqueEscuro)
                VStack(alignment: .leading, spacing: PapagaioTema.Espaco.minimo) {
                    Text("Modelos locais".localized)
                        .font(.headline)
                        .foregroundStyle(PapagaioTema.texto)
                    Text((modelos.resultado?.mensagem ?? "Verificando os modelos…").localized)
                        .font(.callout)
                        .foregroundStyle(PapagaioTema.textoSecundario)
                }
            }

            if let progresso = modelos.progresso {
                ProgressView(value: progresso.fracao) {
                    Text(progresso.peso.nomeArquivo)
                        .font(.caption.weight(.medium))
                } currentValueLabel: {
                    HStack {
                        Text("%@ de %@".localized(
                            ModelosViewModel.formatarTamanho(progresso.bytesRecebidos),
                            ModelosViewModel.formatarTamanho(progresso.bytesTotais)
                        ))

                        if let restante = modelos.restanteDoDownload {
                            Spacer()
                            // Baixar modelos grandes sem previsão nenhuma é o tipo de
                            // espera que faz a pessoa achar que travou.
                            Text(tempoRestante(restante))
                        }
                    }
                    .font(.caption.monospacedDigit())
                }
                .tint(PapagaioTema.destaque)
            }

            if let erro = modelos.erro {
                Label(erro.localized, systemImage: "xmark.octagon.fill")
                    .font(.caption)
                    .foregroundStyle(PapagaioTema.perigo)
            }

            if ofereceNuvem {
                // Antes de baixar qualquer coisa: o resumo pela nuvem privada
                // dispensa os 6,2 GB do Qwen, mas manda a conversa para fora
                // do Mac. As duas opções aparecem juntas, com o custo de cada.
                // Dois rótulos longos: lado a lado quando cabem, empilhados
                // numa janela estreita — nunca truncados.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: PapagaioTema.Espaco.curto) { opcoesDeResumo }
                    VStack(alignment: .leading, spacing: PapagaioTema.Espaco.curto) { opcoesDeResumo }
                }

                Text("Na nuvem privada, a transcrição continua neste Mac. Para gerar o resumo, o texto da conversa é enviado ao Private Cloud Compute da Apple, que não o armazena. O uso tem um limite diário por conta iCloud.".localized)
                    .font(.caption)
                    .foregroundStyle(PapagaioTema.textoSecundario)
                    .fixedSize(horizontal: false, vertical: true)
            } else if nuvemAtivaComDownloadPendente {
                if !modelos.baixando, modelos.pastaEscolhida == nil {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: PapagaioTema.Espaco.curto) { opcoesNaNuvem }
                        VStack(alignment: .leading, spacing: PapagaioTema.Espaco.curto) { opcoesNaNuvem }
                    }
                }

                Text(explicacaoDaNuvemAtiva)
                    .font(.caption)
                    .foregroundStyle(PapagaioTema.textoSecundario)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if modelos.resultado?.bloqueia == false, !modelos.faltando.isEmpty {
                HStack(spacing: PapagaioTema.Espaco.curto) {
                    if modelos.baixando {
                        Button("Cancelar".localized, action: modelos.cancelar)
                            .buttonStyle(BotaoDeContornoPapagaio())
                        Text("O download continua de onde parou se a conexão cair.".localized)
                            .font(.caption)
                            .foregroundStyle(PapagaioTema.textoSecundario)
                    } else {
                        if modelos.pastaEscolhida == nil, !ofereceNuvem, !nuvemAtivaComDownloadPendente {
                            Button(
                                "Baixar modelos (%@)".localized(ModelosViewModel.formatarTamanho(totalFaltando)),
                                action: modelos.baixar
                            )
                            .buttonStyle(BotaoPrincipalPapagaio())
                        }
                        Button("Escolher pasta…".localized) { escolhendoPasta = true }
                            .buttonStyle(BotaoDeContornoPapagaio())
                        if modelos.pastaEscolhida != nil {
                            Button("Usar pasta do app".localized, action: aoUsarPastaDoApp)
                                .buttonStyle(BotaoDeContornoPapagaio())
                        }
                    }
                }

                Text(descricaoDaPasta)
                    .font(.caption)
                    .foregroundStyle(PapagaioTema.textoSecundario)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                    .truncationMode(.middle)
            }
        }
        .padding(PapagaioTema.Espaco.largo)
        .cartaoPapagaio()
        .fileImporter(
            isPresented: $escolhendoPasta,
            allowedContentTypes: [.folder]
        ) { resultado in
            guard case let .success(url) = resultado,
                  url.startAccessingSecurityScopedResource()
            else { return }
            defer { url.stopAccessingSecurityScopedResource() }
            aoEscolherPasta(url)
        }
    }

    private var totalFaltando: Int64 {
        modelos.faltando.reduce(0) { $0 + $1.bytes }
    }

    // MARK: - Resumo pela nuvem privada

    /// O que ainda falta baixar se o resumo for para a nuvem: o Qwen deixa
    /// de ser exigido.
    private var faltandoNaNuvem: [PesoDeModelo] {
        modelos.faltando.filter { $0 != Pesos.qwen35_9B }
    }

    /// A nuvem privada resolve o que está impedindo o resumo local: o Qwen
    /// ainda não foi baixado, ou não cabe na memória deste Mac.
    private var ofereceNuvem: Bool {
        guard modelos.modo == .local, modelos.nuvemDisponivel, !modelos.baixando else { return false }
        switch modelos.resultado {
        case let .pesosFaltando(pesos):
            return pesos.contains(Pesos.qwen35_9B)
        case let .ramInsuficiente(instalada, _):
            return instalada >= Preflight.ramMinimaNaNuvem
        default:
            return false
        }
    }

    /// O modo nuvem já está ativo (por ativação automática sem Qwen ou por
    /// escolha salva), mas ainda falta baixar o Whisper para transcrever.
    private var nuvemAtivaComDownloadPendente: Bool {
        modelos.modo == .nuvemPrivada
            && modelos.resultado?.bloqueia == false
            && !modelos.faltando.isEmpty
    }

    private var explicacaoDaNuvemAtiva: String {
        if modelos.nuvemAtivadaAutomaticamente {
            return "Sem o modelo local baixado, o resumo usa automaticamente a nuvem privada da Apple. A transcrição continua neste Mac; para gerar o resumo, o texto da conversa é enviado ao Private Cloud Compute da Apple, que não o armazena. O uso tem um limite diário por conta iCloud.".localized
        }
        return "Na nuvem privada, a transcrição continua neste Mac. Para gerar o resumo, o texto da conversa é enviado ao Private Cloud Compute da Apple, que não o armazena. O uso tem um limite diário por conta iCloud.".localized
    }

    @ViewBuilder
    private var opcoesNaNuvem: some View {
        Button(
            "Baixar modelo de transcrição (%@)".localized(ModelosViewModel.formatarTamanho(totalFaltando)),
            action: modelos.baixar
        )
        .buttonStyle(BotaoPrincipalPapagaio())
        if !modelos.qwenBaixado, Preflight.ramInstalada >= Preflight.ramMinima {
            let totalLocal = ModelosViewModel.formatarTamanho(totalFaltando + Pesos.qwen35_9B.bytes)
            Button(
                "Tudo neste Mac — baixar %@".localized(totalLocal),
                action: usarEsteMac
            )
            .buttonStyle(BotaoDeContornoPapagaio())
        }
    }

    @ViewBuilder
    private var opcoesDeResumo: some View {
        Button(rotuloDaNuvem, action: usarNuvem)
            .buttonStyle(BotaoPrincipalPapagaio())
        if modelos.resultado?.bloqueia == false, modelos.pastaEscolhida == nil {
            Button(
                "Tudo neste Mac — baixar %@".localized(ModelosViewModel.formatarTamanho(totalFaltando)),
                action: usarEsteMac
            )
            .buttonStyle(BotaoDeContornoPapagaio())
        }
    }

    private var rotuloDaNuvem: String {
        let bytes = faltandoNaNuvem.reduce(0) { $0 + $1.bytes }
        guard bytes > 0, modelos.pastaEscolhida == nil else {
            return "Resumo pela nuvem privada da Apple".localized
        }
        return "Resumo pela nuvem privada da Apple — baixar %@".localized(ModelosViewModel.formatarTamanho(bytes))
    }

    private func usarNuvem() {
        modelos.escolherModo(.nuvemPrivada)
        // Na pasta do app, o que ainda faltar (o Whisper) começa a baixar já.
        if modelos.pastaEscolhida == nil { modelos.baixar() }
    }

    private func usarEsteMac() {
        modelos.escolherModo(.local)
        modelos.baixar()
    }

    private var descricaoDaPasta: String {
        if let escolhida = modelos.pastaEscolhida {
            return "Pasta ativa: %@".localized(escolhida.path)
        }
        return "Você também pode apontar uma pasta que já tenha os modelos GGUF.".localized
    }

    /// Arredonda para a unidade que a pessoa consegue usar: ninguém planeja a
    /// tarde com base em "faltam 2.847 segundos".
    private func tempoRestante(_ segundos: TimeInterval) -> String {
        if segundos < 60 { return "menos de 1 min".localized }
        let minutos = Int((segundos / 60).rounded())
        if minutos < 60 { return "cerca de %d min".localized(minutos) }
        let horas = segundos / 3600
        return "cerca de %.1f h".localized(horas)
    }
}
