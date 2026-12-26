import PapagaioCore
import SwiftUI

enum AbaDosAjustes: String, Hashable {
    case geral, transcricao, resumo, conexoes
}

/// Os Ajustes na janela do sistema (⌘,), nas mesmas partes do iPhone: quem transcreve, onde sai o resumo e, só
/// aqui, as contas ligadas.
struct AjustesDoMac: View {
    let ambiente: AmbienteDoMac
    @AppStorage("aparenciaDoApp") private var aparencia = AparenciaDoApp.sistema
    #if DEBUG
    @State private var aba: AbaDosAjustes = Demonstracao.ativa ? Demonstracao.abaDosAjustes : .geral
    #else
    @State private var aba: AbaDosAjustes = .geral
    #endif

    var body: some View {
        TabView(selection: $aba) {
            Tab("Geral".localized, systemImage: "gearshape", value: AbaDosAjustes.geral) {
                GeralNosAjustes(aparencia: $aparencia)
            }
            Tab("Transcrição".localized, systemImage: "waveform", value: AbaDosAjustes.transcricao) {
                TranscricaoNosAjustes(ambiente: ambiente)
            }
            Tab("Resumo".localized, systemImage: "text.alignleft", value: AbaDosAjustes.resumo) {
                ResumoNosAjustes(ambiente: ambiente)
            }
            Tab("Conexões".localized, systemImage: "link", value: AbaDosAjustes.conexoes) {
                ConexoesNosAjustes(ambiente: ambiente)
            }
        }
        .frame(width: 580)
        .tint(OmuTema.destaqueEscuro)
        .preferredColorScheme(aparencia.esquemaPreferido)
    }
}

/// O formulário de cada aba, na paleta do app e da altura do que tem dentro.
struct PaginaDosAjustes<Conteudo: View>: View {
    @ViewBuilder let conteudo: Conteudo

    var body: some View {
        Form { conteudo }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .background(OmuTema.fundo)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// O que explica uma escolha, embaixo dela.
struct ExplicacaoNosAjustes: View {
    private let texto: String
    private let tom: Color

    init(_ texto: String, tom: Color = OmuTema.textoSecundario) {
        self.texto = texto
        self.tom = tom
    }

    var body: some View {
        Text(texto)
            .font(OmuTema.Tipo.nota)
            .foregroundStyle(tom)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Uma chave com o que muda ao ligá-la.
struct ChaveNosAjustes: View {
    let titulo: String
    let explicacao: String
    @Binding var ligada: Bool

    var body: some View {
        Toggle(isOn: $ligada) {
            Text(titulo)
            ExplicacaoNosAjustes(explicacao)
        }
    }
}

// MARK: - Geral

private struct GeralNosAjustes: View {
    @Binding var aparencia: AparenciaDoApp
    @AppStorage("painelFlutuanteDuranteGravacao") private var painel = true
    @AppStorage("exibirFichaAutomaticamente") private var ficha = true

    var body: some View {
        PaginaDosAjustes {
            Section("Aparência".localized) {
                HStack(spacing: OmuTema.Espaco.medio) {
                    ForEach(AparenciaDoApp.allCases) { opcao in
                        AmostraDeAparencia(opcao: opcao, escolhida: aparencia == opcao) { aparencia = opcao }
                    }
                }
                .padding(.vertical, 6)
            }
            Section("Enquanto grava".localized) {
                ChaveNosAjustes(
                    titulo: "Mostrar o painel sobre os outros apps".localized,
                    explicacao: "Com o Ōmu atrás de outra janela, a bola, o tempo e o campo de notas ficam à vista.".localized,
                    ligada: $painel
                )
            }
            Section("Depois de transcrever".localized) {
                ChaveNosAjustes(
                    titulo: "Abrir a ficha da conversa".localized,
                    explicacao: "Para dizer quem participou e do que se trata assim que o texto fica pronto.".localized,
                    ligada: $ficha
                )
            }
        }
    }
}

/// Uma janela em miniatura em cada aparência: a escolha é visual, e as três lado a lado respondem sem precisar
/// aplicar e desfazer.
private struct AmostraDeAparencia: View {
    let opcao: AparenciaDoApp
    let escolhida: Bool
    let aoEscolher: () -> Void

    var body: some View {
        Button(action: aoEscolher) {
            VStack(spacing: OmuTema.Espaco.curto) {
                miniatura
                    .frame(height: 62)
                    .clipShape(.rect(cornerRadius: OmuTema.Raio.controle))
                    .overlay {
                        RoundedRectangle(cornerRadius: OmuTema.Raio.controle, style: .continuous)
                            .strokeBorder(escolhida ? OmuTema.destaque : OmuTema.borda.opacity(0.7), lineWidth: escolhida ? 2.5 : 1)
                    }
                Text(opcao.titulo)
                    .font(OmuTema.Tipo.apoio.weight(escolhida ? .semibold : .regular))
                    .foregroundStyle(escolhida ? OmuTema.destaqueEscuro : OmuTema.textoSecundario)
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(opcao.descricao)
        .accessibilityLabel("Aparência %@".localized(opcao.titulo))
        .accessibilityHint(opcao.descricao)
        .accessibilityAddTraits(escolhida ? .isSelected : [])
    }

    @ViewBuilder
    private var miniatura: some View {
        switch opcao {
        case .claro: Janelinha().environment(\.colorScheme, .light)
        case .escuro: Janelinha().environment(\.colorScheme, .dark)
        case .sistema:
            Janelinha().environment(\.colorScheme, .light)
                .overlay {
                    Janelinha().environment(\.colorScheme, .dark)
                        .mask(alignment: .trailing) { GeometryReader { Rectangle().frame(width: $0.size.width / 2).offset(x: $0.size.width / 2) } }
                }
        }
    }

    private struct Janelinha: View {
        @Environment(\.colorScheme) private var esquema

        /// As cores do tema seguem a janela de verdade; a miniatura precisa das da aparência que ela mostra.
        private func cor(_ cor: Color) -> Color { Color(cor.resolve(in: ambienteDaCor)) }
        private var ambienteDaCor: EnvironmentValues {
            var valores = EnvironmentValues()
            valores.colorScheme = esquema
            return valores
        }

        var body: some View {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 5) {
                    linha(16)
                    linha(22)
                    linha(14)
                    Spacer(minLength: 0)
                    Circle().fill(cor(OmuTema.gravar)).frame(width: 11).frame(maxWidth: .infinity)
                }
                .padding(7)
                .frame(width: 38)
                .background(cor(OmuTema.superficieSuave))
                VStack(alignment: .leading, spacing: 5) {
                    Capsule().fill(cor(OmuTema.destaqueEscuro)).frame(width: 40, height: 5)
                    linha(62)
                    linha(54)
                    linha(30)
                    Spacer(minLength: 0)
                }
                .padding(9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(cor(OmuTema.fundo))
            }
        }

        private func linha(_ largura: CGFloat) -> some View {
            Capsule().fill(cor(OmuTema.textoSecundario).opacity(0.45)).frame(width: largura, height: 3)
        }
    }
}
