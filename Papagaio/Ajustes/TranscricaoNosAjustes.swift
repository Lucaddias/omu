import PapagaioCore
import SwiftUI

/// Quem transforma o áudio em texto, com o que falta baixar para isso, e o que o app faz sozinho depois.
struct TranscricaoNosAjustes: View {
    @Bindable var ambiente: AmbienteDoMac
    @AppStorage("mostrarPorcentagemConfianca") private var porcentagem = true
    @State private var usaNomes = PromptDeEntidades.habilitado()

    var body: some View {
        PaginaDosAjustes {
            if let modelos = ambiente.modelos {
                quemTranscreve(modelos)
                if modelos.motor == .whisper { ModeloDoWhisper(ambiente: ambiente, modelos: modelos) }
            } else {
                Section { ExplicacaoNosAjustes("Abrindo a biblioteca…".localized) }
            }
            Section("Automático".localized) {
                ChaveNosAjustes(
                    titulo: "Transcrever e resumir assim que a gravação acaba".localized,
                    explicacao: "Desligado, cada conversa espera você pedir.".localized,
                    ligada: $ambiente.processamentoAutomatico
                )
                ChaveNosAjustes(
                    titulo: "Reconhecer nomes pelos Contatos e Calendário".localized,
                    explicacao: "O Ōmu olha quem está no evento do horário da gravação para acertar a grafia. Esses nomes não saem do Mac.".localized,
                    ligada: nomes
                )
            }
            Section("Texto duvidoso".localized) {
                ChaveNosAjustes(
                    titulo: "Mostrar a confiança em porcentagem".localized,
                    explicacao: "Vale quando os trechos duvidosos estão destacados na transcrição.".localized,
                    ligada: $porcentagem
                )
            }
        }
        .onAppear { ambiente.modelos?.verificar() }
    }

    private func quemTranscreve(_ modelos: ModelosViewModel) -> some View {
        Section("Quem transcreve".localized) {
            Picker("Quem transcreve".localized, selection: Binding { modelos.motor } set: { modelos.escolherMotor($0) }) {
                opcao("Mac (recomendado)".localized, "Usa o reconhecimento da Apple, sem baixar nada.".localized).tag(MotorDeTranscricao.apple)
                opcao("Whisper", "Transcreve neste Mac depois que você baixar uma das opções abaixo.".localized).tag(MotorDeTranscricao.whisper)
            }
            .pickerStyle(.radioGroup)
            .labelsHidden()
        }
    }

    private func opcao(_ titulo: String, _ detalhe: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(titulo)
            ExplicacaoNosAjustes(detalhe)
        }
        .padding(.vertical, 3)
    }

    /// Ligar pede o acesso ao macOS na hora, com a explicação à vista. Negado, a chave volta sozinha.
    private var nomes: Binding<Bool> {
        Binding { usaNomes } set: { ligar in
            usaNomes = ligar
            UserDefaults.standard.set(ligar, forKey: PromptDeEntidades.chaveDaPreferencia)
            guard ligar else { return }
            Task { @MainActor in
                usaNomes = await PromptDeEntidades.pedirAcesso()
                UserDefaults.standard.set(usaNomes, forKey: PromptDeEntidades.chaveDaPreferencia)
            }
        }
    }
}

/// O tamanho do Whisper, em que pé está o download e a pasta de onde ele sai.
private struct ModeloDoWhisper: View {
    let ambiente: AmbienteDoMac
    let modelos: ModelosViewModel

    var body: some View {
        Section {
            Picker("Tamanho".localized, selection: Binding { modelos.modeloWhisper } set: { modelos.escolherModelo($0) }) {
                ForEach(ModeloWhisper.allCases, id: \.self) { modelo in
                    Text("\(modelo.nomeNosAjustes) · \(ModelosViewModel.formatarTamanho(modelo.peso.bytes))").tag(modelo)
                }
            }
            ExplicacaoNosAjustes(modelos.modeloWhisper.detalheNosAjustes)
            situacao
            PastaDosModelos(ambiente: ambiente, modelos: modelos)
        } header: {
            Text("Whisper")
        }
    }

    @ViewBuilder
    private var situacao: some View {
        if modelos.baixando, !modelos.baixandoResumo {
            ProgressoDoDownload(modelos: modelos)
        } else if modelos.pronto {
            Label("Pronto para usar".localized, systemImage: "checkmark.circle.fill").foregroundStyle(OmuTema.sucesso)
        } else if !modelos.faltando.isEmpty, modelos.pastaEscolhida == nil {
            LabeledContent("Falta baixar".localized) {
                Button("Baixar %@".localized(ModelosViewModel.formatarTamanho(modelos.modeloWhisper.peso.bytes))) { modelos.baixar() }
                    .disabled(modelos.baixando)
            }
        } else if let mensagem = modelos.resultado?.mensagem {
            ExplicacaoNosAjustes(mensagem.localized, tom: OmuTema.aviso)
        }
        if let erro = modelos.erro { ExplicacaoNosAjustes(erro.localized, tom: OmuTema.perigo) }
    }

}

/// De onde saem os modelos: a pasta do app, que baixa sozinha, ou uma que a pessoa já tem.
struct PastaDosModelos: View {
    let ambiente: AmbienteDoMac
    let modelos: ModelosViewModel
    @State private var escolhendoPasta = false

    var body: some View {
        LabeledContent {
            HStack {
                if modelos.pastaEscolhida != nil { Button("Usar a do app".localized) { ambiente.usarPastaDoApp() } }
                Button("Escolher…".localized) { escolhendoPasta = true }
            }
        } label: {
            Text("Pasta dos modelos".localized)
            ExplicacaoNosAjustes(modelos.pastaEscolhida?.path ?? "A do app. Se você já tem os modelos em outra pasta, aponte para ela.".localized)
        }
        .disabled(modelos.baixando)
        .fileImporter(isPresented: $escolhendoPasta, allowedContentTypes: [.folder]) { resultado in
            guard case let .success(url) = resultado, url.startAccessingSecurityScopedResource() else { return }
            defer { url.stopAccessingSecurityScopedResource() }
            ambiente.escolherPastaDeModelos(url)
        }
    }
}

/// Quanto já veio e quanto falta. Baixar gigabytes sem previsão nenhuma parece que travou.
struct ProgressoDoDownload: View {
    let modelos: ModelosViewModel

    var body: some View {
        LabeledContent {
            Button("Cancelar".localized) { modelos.cancelar() }
        } label: {
            ProgressView(value: modelos.progresso?.fracao ?? 0) {
                Text("Baixando…".localized)
            } currentValueLabel: {
                Text(andamento).monospacedDigit()
            }
        }
    }

    private var andamento: String {
        guard let progresso = modelos.progresso else { return "Começando".localized }
        let quanto = "%@ de %@".localized(
            ModelosViewModel.formatarTamanho(progresso.bytesRecebidos), ModelosViewModel.formatarTamanho(progresso.bytesTotais)
        )
        return modelos.restanteDoDownload.map { "\(quanto) · \(Self.falta($0))" } ?? quanto
    }

    /// Ninguém planeja a tarde com "faltam 2.847 segundos".
    static func falta(_ segundos: TimeInterval) -> String {
        if segundos < 60 { return "menos de 1 min".localized }
        let minutos = Int((segundos / 60).rounded())
        return minutos < 60 ? "cerca de %d min".localized(minutos) : "cerca de %.1f h".localized(segundos / 3_600)
    }
}
