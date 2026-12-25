import PapagaioCore
import SwiftUI

struct TranscricaoNosAjustes: View {
    let store: OmuIOSStore
    var gerenciarWhisper = false
    @Environment(\.scenePhase) private var fase
    @State private var idiomaDisponivel: Bool?
    @State private var confirmarRemocao = false
    @State private var removendo = false
    @State private var parcial: Int64 = 0
    var retrato: EstadoDoWhisper? = nil

    struct EstadoDoWhisper {
        var instalado = false
        var progresso: Double? = nil
        var recebidos: Int64 = 0
        var erro: String? = nil
    }

    private var estado: EstadoDoWhisper {
        retrato ?? EstadoDoWhisper(instalado: modelos.whisperBaixado,
                                  progresso: modelos.baixando ? modelos.progresso : nil,
                                  recebidos: modelos.bytesBaixados, erro: modelos.erroDownload)
    }

    private var consultaDoParcial: [String] { [modelos.modelo.rawValue, String(modelos.baixando)] }

    private var modelos: ModelosIOS { store.modelos }
    private var motivo: String? {
        if store.gravador.emCurso { return "Aguarde o fim da gravação para mudar a transcrição." }
        if store.processador.ocupado { return "Aguarde a conclusão das conversas em andamento para mudar a transcrição." }
        if estado.progresso != nil { return "Aguarde ou cancele o download para mudar a transcrição." }
        if removendo { return "Aguarde a remoção do Whisper." }
        return nil
    }

    private var mostraWhisper: Bool { gerenciarWhisper || modelos.motor == .whisper }

    var body: some View {
        TelaDeAjustes {
            if !gerenciarWhisper {
                GrupoDeAjustes("Transcrição no aparelho") {
                    escolha("iPhone (recomendado)", detalhe: "Usa o reconhecimento da Apple, sem baixar o Whisper.",
                            selecionada: modelos.motor == .apple) { modelos.motor = .apple }
                    escolha("Whisper", detalhe: "Transcreve no iPhone depois que você baixar uma opção abaixo.",
                            selecionada: modelos.motor == .whisper) { modelos.motor = .whisper }
                }
            }
            if let motivo { ExplicacaoDeAjustes(motivo) }
            if !gerenciarWhisper {
                GrupoDeAjustes("Idioma do aparelho") {
                    LinhaDeAjustes("Reconhecimento da Apple", valor: statusDoIdioma)
                }
                if idiomaDisponivel == false {
                    ExplicacaoDeAjustes("Em Ajustes › Geral › Teclado, ative o Ditado e confira se o idioma está nos teclados. Se continuar indisponível, use o Whisper.")
                }
            }
            if mostraWhisper {
                GrupoDeAjustes("Tamanho do Whisper") {
                    ForEach(ModeloWhisper.allCases, id: \.self) { perfil in
                        escolha(perfil.tituloNosAjustes, detalhe: perfil.detalheNosAjustes,
                                selecionada: modelos.modelo == perfil) { modelos.modelo = perfil }
                    }
                }
                if gerenciarWhisper, !estado.instalado, parcial == 0, estado.progresso == nil {
                    ExplicacaoDeAjustes("Esta opção do Whisper não ocupa espaço neste iPhone.")
                }
                if gerenciarWhisper {
                    ExplicacaoDeAjustes("O tamanho selecionado também vale para próximas transcrições com Whisper.")
                }
                if let erro = estado.erro {
                    ExplicacaoDeAjustes(DadosDosAjustes.erroDeDownload(erro), erro: true)
                    ExplicacaoDeAjustes("Confira a conexão e o espaço livre. Você pode tentar novamente ou mudar para o iPhone.")
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if mostraWhisper { acoesDoWhisper }
        }
        .task(id: consultaDoParcial) { await atualizarParcial() }
        .task(id: fase) {
            guard fase == .active, !gerenciarWhisper else { return }
            let instalado = await TranscricaoApple.idiomaInstalado(.current)
            if !Task.isCancelled { idiomaDisponivel = instalado != nil }
        }
    }

    private func atualizarParcial() async {
        guard !modelos.baixando else { return }
        let pasta = Armazenamento(raiz: store.ambiente.raiz).pastaDeModelos
        let bytes = await DownloadDeModelos(pastaDeModelos: pasta).bytesParciais(de: modelos.modelo.peso)
        if !Task.isCancelled { parcial = bytes }
    }

    private var statusDoIdioma: String {
        switch idiomaDisponivel {
        case true?: "Disponível"
        case false?: "Indisponível"
        case nil: "Verificando…"
        }
    }

    private func escolha(_ titulo: String, detalhe: String, selecionada: Bool, acao: @escaping () -> Void) -> some View {
        Button(action: acao) {
            HStack(alignment: .top, spacing: OmuIOSTema.Espaco.medio) {
                VStack(alignment: .leading, spacing: OmuIOSTema.Espaco.minimo) {
                    Text(titulo).font(.body.weight(selecionada ? .semibold : .regular))
                    ExplicacaoDeAjustes(detalhe)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: selecionada ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selecionada ? OmuIOSTema.destaqueEscuro : OmuIOSTema.textoSecundario)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, OmuIOSTema.Espaco.medio)
            .frame(minHeight: OmuIOSTema.alvoDeToque)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selecionada ? .isSelected : [])
        .disabled(motivo != nil)
    }

    private var acoesDoWhisper: some View {
        RodapeDosAjustes {
            if let progresso = estado.progresso {
                ProgressView(value: progresso) {
                    Text("Baixando Whisper")
                } currentValueLabel: {
                    Text("\(EspacoDosAjustes.formatar(estado.recebidos)) de \(modelos.tamanhoDoModelo)")
                        .monospacedDigit()
                }
                .font(.footnote)
                .foregroundStyle(OmuIOSTema.texto)
                Button("Cancelar download", action: modelos.cancelarDownload)
                    .buttonStyle(.omuSecundario(larguraTotal: true))
            } else if estado.instalado || (gerenciarWhisper && parcial > 0) {
                let tamanho = estado.instalado ? modelos.tamanhoDoModelo : EspacoDosAjustes.formatar(parcial)
                let arquivo = estado.instalado ? "Whisper" : "download incompleto do Whisper"
                Button("Remover \(arquivo) · \(tamanho)") { confirmarRemocao = true }
                    .buttonStyle(.omuSecundario(larguraTotal: true))
                    .disabled(motivo != nil)
                    .confirmationDialog(
                        "Remover \(arquivo) de \(tamanho)?",
                        isPresented: $confirmarRemocao, titleVisibility: .visible
                    ) {
                        Button("Remover Whisper", role: .destructive) {
                            guard motivo == nil else { return }
                            removendo = true
                            Task {
                                await modelos.remover()
                                await atualizarParcial()
                                removendo = false
                                if modelos.whisperBaixado || parcial > 0 {
                                    store.avisos.erro("Não foi possível remover o Whisper. Tente novamente.")
                                }
                            }
                        }
                        Button("Cancelar", role: .cancel) {}
                    } message: {
                        Text("Suas conversas e transcrições continuam salvas. Para voltar a usar esta opção, baixe o Whisper novamente.")
                    }
            } else if modelos.motor == .whisper {
                Button(estado.erro == nil
                    ? "Baixar Whisper · \(modelos.tamanhoDoModelo)" : "Tentar baixar novamente") {
                    modelos.baixar()
                }
                .buttonStyle(.omuPrincipal(larguraTotal: true))
                .disabled(motivo != nil)
            }
        }
    }
}

private extension ModeloWhisper {
    var tituloNosAjustes: String {
        let nome: String
        switch self {
        case .tiny: nome = "Compacto"
        case .base: nome = "Leve"
        case .small: nome = "Equilibrado"
        case .turbo: nome = "Detalhado"
        }
        return "\(nome) · \(EspacoDosAjustes.formatar(peso.bytes))"
    }

    var detalheNosAjustes: String {
        switch self {
        case .tiny: "Ocupa menos espaço. Indicado para falas claras, com pouco ruído."
        case .base: "Um pouco mais de detalhe sem ocupar muito espaço."
        case .small: "Mais capacidade para reconhecer palavras em falas variadas."
        case .turbo: "Mais espaço e memória para lidar com conversas difíceis."
        }
    }
}
