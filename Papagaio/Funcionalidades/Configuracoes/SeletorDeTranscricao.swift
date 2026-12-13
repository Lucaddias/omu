import PapagaioCore
import SwiftUI

struct ConfiguracaoDaFala: View {
    let modelos: ModelosViewModel

    var body: some View {
        SeletorDeTranscricao(modelos: modelos)
        if !modelos.faltando.isEmpty, modelos.pastaEscolhida == nil, !modelos.baixandoResumo {
            if modelos.baixando {
                ProgressoDeModelo(modelos: modelos)
            } else {
                let tamanho = ModelosViewModel.formatarTamanho(modelos.modeloWhisper.peso.bytes)
                Button("Baixar modelo de transcrição (%@)".localized(tamanho)) {
                    modelos.baixar()
                }
            }
        }
    }
}

struct SeletorDeTranscricao: View {
    let modelos: ModelosViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: PapagaioTema.Espaco.curto) {
            Picker("Transcrição".localized, selection: Binding(
                get: { modelos.motor }, set: { modelos.escolherMotor($0) }
            )) {
                Text("Apple").tag(MotorDeTranscricao.apple)
                Text("Whisper").tag(MotorDeTranscricao.whisper)
            }

            if modelos.motor == .whisper {
                Picker("Modelo".localized, selection: Binding(
                    get: { modelos.modeloWhisper }, set: { modelos.escolherModelo($0) }
                )) {
                    ForEach(ModeloWhisper.allCases, id: \.self) { modelo in
                        Text("\(modelo.nome) · \(ModelosViewModel.formatarTamanho(modelo.peso.bytes))")
                            .tag(modelo)
                    }
                }
                Text("A precisão varia conforme o idioma e o áudio. Os modelos menores usam menos espaço.".localized)
                    .font(PapagaioTema.Tipo.apoio)
            } else {
                Text("A Apple transcreve neste Mac com os idiomas disponíveis para uso offline.".localized)
                    .font(PapagaioTema.Tipo.apoio)
            }
        }
    }
}

struct ProgressoDeModelo: View {
    let modelos: ModelosViewModel

    var body: some View {
        HStack {
            if let progresso = modelos.progresso {
                ProgressView(value: progresso.fracao) {
                    Text(progresso.peso.nomeArquivo)
                }
            } else {
                ProgressView().controlSize(.small)
            }
            Button("Cancelar".localized) { modelos.cancelar() }
        }
    }
}
