import PapagaioCore
import SwiftUI

/// O que falta para transcrever, no alto da lista. Quem transcreve com o próprio Mac não a vê: não falta nada.
struct FaixaDosModelos: View {
    let modelos: ModelosViewModel
    let aoAbrirAjustes: () -> Void

    var body: some View {
        if let aviso = Aviso(modelos) {
            HStack(alignment: .center, spacing: OmuTema.Espaco.curto) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(aviso.texto)
                        .font(OmuTema.Tipo.nota)
                        .foregroundStyle(OmuTema.texto)
                        .fixedSize(horizontal: false, vertical: true)
                    if let fracao = aviso.andamento { ProgressView(value: fracao).tint(OmuTema.destaque) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                switch aviso.acao {
                case .baixar: Button("Baixar".localized) { modelos.baixar() }
                case .cancelar: Button("Cancelar".localized) { modelos.cancelar() }
                case .ajustes: Button("Ajustes".localized, action: aoAbrirAjustes)
                }
            }
            .buttonStyle(EstiloDeBotaoNaLinha())
            .padding(OmuTema.Espaco.medio)
            .background(OmuTema.superficieSuave, in: .rect(cornerRadius: OmuTema.Raio.controle))
            .padding(.horizontal, OmuTema.Espaco.medio)
            .padding(.bottom, OmuTema.Espaco.curto)
            .accessibilityElement(children: .contain)
        }
    }

    struct Aviso: Equatable {
        enum Acao { case baixar, cancelar, ajustes }

        let texto: String
        let acao: Acao
        var andamento: Double?
    }
}

extension FaixaDosModelos.Aviso {
    /// `nil`: está tudo pronto.
    @MainActor
    init?(_ modelos: ModelosViewModel) {
        if modelos.baixando {
            let fracao = modelos.progresso?.fracao ?? 0
            let percentual = Int((fracao * 100).rounded())
            let texto = modelos.baixandoResumo
                ? "Baixando o modelo do resumo: %d%%".localized(percentual)
                : "Baixando o Whisper: %d%%".localized(percentual)
            self.init(texto: texto, acao: .cancelar, andamento: fracao)
            return
        }
        guard let resultado = modelos.resultado, !modelos.pronto else { return nil }
        self.init(resultado, tamanho: modelos.modeloWhisper.peso.bytes, naPastaDaPessoa: modelos.pastaEscolhida != nil)
    }

    init(_ resultado: ResultadoPreflight, tamanho: Int64, naPastaDaPessoa: Bool) {
        guard case .pesosFaltando = resultado else {
            self.init(texto: resultado.mensagem.localized, acao: .ajustes)
            return
        }
        if naPastaDaPessoa {
            self.init(texto: "O Whisper não está na pasta que você escolheu.".localized, acao: .ajustes)
        } else {
            let quanto = ModelosViewModel.formatarTamanho(tamanho)
            self.init(texto: "Para transcrever com o Whisper, falta baixar %@.".localized(quanto), acao: .baixar)
        }
    }
}
