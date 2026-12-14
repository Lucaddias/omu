import SwiftUI

/// A janela flutuante permite notas por teclado e cronômetro a cada segundo. WidgetKit não oferece campo de texto, usa timeline e o Mac não tem Live Activities.
/// A largura real habilita notas a partir de 300 pt e a lista acima de 440 pt. O padrão de 340 × 190 pt cabe em telas pequenas.
struct PainelFlutuanteDeGravacao: View {
    @Bindable var gravador: GravadorViewModel
    let aoAbrirNoApp: () -> Void
    /// Encolhe o painel até o tamanho mínimo, ou devolve pro tamanho de antes — o mesmo botão faz as duas coisas, dependendo do tamanho
    /// atual (ver `botaoDeTamanho`). Só a própria pessoa aciona isso, pelo botão; nada acontece sozinho por causa de arrasto.
    let aoAlternarTamanho: () -> Void

    @State private var largura: CGFloat = 0
    @FocusState private var focoNaNota: Bool

    private var exibindoNota: Bool { largura >= 300 }
    private var exibindoLista: Bool { largura >= 440 }

    var body: some View {
        VStack(alignment: .leading, spacing: PapagaioTema.Espaco.medio) {
            transporte

            if exibindoNota {
                campoDeNota
            }

            if exibindoLista, !gravador.notasDaGravacao.isEmpty {
                Divider()
                listaDeNotas
            }
        }
        .padding(PapagaioTema.Espaco.medio)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(PapagaioTema.fundo)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { largura = $0 }
        .animation(.snappy(duration: 0.2), value: exibindoNota)
        .animation(.snappy(duration: 0.2), value: exibindoLista)
    }

    // MARK: - Transporte

    private var transporte: some View {
        HStack(spacing: PapagaioTema.Espaco.curto) {
            // O ponto pisca só gravando: parado, ele viraria enfeite e a pessoa
            // deixaria de notar a diferença entre gravando e pausado.
            Circle()
                .fill(gravador.pausado ? PapagaioTema.aviso : PapagaioTema.perigo)
                .frame(width: 9, height: 9)
                .opacity(gravador.pausado ? 1 : 0.35)
                .animation(
                    gravador.pausado
                        ? .default
                        : .easeInOut(duration: 0.9).repeatForever(autoreverses: true),
                    value: gravador.pausado
                )

            Text(gravador.tempoDeGravacao.comoCronometro)
                .font(.system(.title3, design: .monospaced).weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(PapagaioTema.texto)

            Spacer(minLength: PapagaioTema.Espaco.curto)

            BotaoDoSelo(
                simbolo: gravador.pausado ? "play.fill" : "pause.fill",
                ajuda: gravador.pausado ? "Continuar".localized : "Pausar".localized
            ) {
                Task {
                    if gravador.pausado {
                        await gravador.continuar()
                    } else {
                        await gravador.pausar()
                    }
                }
            }

            BotaoDoSelo(simbolo: "stop.fill", ajuda: "Finalizar gravação".localized) {
                Task { await gravador.alternarGravacao() }
            }

            BotaoDoSelo(simbolo: "xmark", ajuda: "Cancelar gravação".localized, perigo: true) {
                Task { await gravador.cancelarComConfirmacao() }
            }

            if exibindoNota {
                // Só aparece com espaço de sobra: no mínimo, mais um botão aqui voltava a apertar tudo perto do cronômetro.
                BotaoDoSelo(simbolo: "arrow.up.left.square", ajuda: "Abrir no app".localized) {
                    aoAbrirNoApp()
                }
                BotaoDoSelo(simbolo: "pip.enter", ajuda: "Minimizar".localized) {
                    aoAlternarTamanho()
                }
            } else {
                // No mínimo, um botão só faz o trabalho dos dois de cima: volta pro tamanho de antes, de onde dá pra abrir a
                // nota e (se precisar) voltar ao app pelo mesmo caminho de sempre.
                BotaoDoSelo(simbolo: "arrow.up.left.and.arrow.down.right", ajuda: "Restaurar tamanho".localized) {
                    aoAlternarTamanho()
                }
            }
        }
    }

    // MARK: - Nota

    /// Mesmo fluxo das outras duas telas: escreve e aperta Enter. Antes havia aqui um caminho próprio — "Crítica", "Marcar instante" e "Salvar nota" como botões — enquanto a tela
    /// de gravação e a aba Notas já usavam só o Enter. Três lugares para a mesma tarefa, com três gestos diferentes, é o tipo de inconsistência que a pessoa paga reaprendendo.
    private var campoDeNota: some View {
        VStack(alignment: .leading, spacing: PapagaioTema.Espaco.minimo) {
            HStack(alignment: .top, spacing: PapagaioTema.Espaco.curto) {
                Text(gravador.tempoDeGravacao.comoCronometro)
                    .font(.system(.caption, design: .monospaced).weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(PapagaioTema.destaqueEscuro)
                    .padding(.top, 3)

                TextField("Escreva e pressione Enter…".localized, text: $gravador.rascunhoDaNota, axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(1...4)
                    .focused($focoNaNota)
                    .onSubmit { salvarNota() }
            }
            .padding(PapagaioTema.Espaco.curto)
            .background(PapagaioTema.superficie, in: RoundedRectangle(cornerRadius: PapagaioTema.raioDeControle, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: PapagaioTema.raioDeControle, style: .continuous)
                    .stroke(
                        focoNaNota ? PapagaioTema.destaque.opacity(0.58) : PapagaioTema.borda,
                        lineWidth: 1
                    )
            }

            Text("Enter salva · Enter vazio marca o instante".localized)
                .font(.caption2)
                .foregroundStyle(PapagaioTema.textoSecundario)
        }
    }

    private func salvarNota() {
        if gravador.rascunhoDaNota.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            gravador.inserirMarcador()
        } else {
            gravador.adicionarNota()
        }
        focoNaNota = true
    }

    // MARK: - Notas registradas

    private var listaDeNotas: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: PapagaioTema.Espaco.curto) {
                // Mais recentes em cima: durante a gravação, o que interessa é conferir o que acabou de ser anotado.
                ForEach(gravador.notasDaGravacao.reversed()) { nota in
                    HStack(alignment: .firstTextBaseline, spacing: PapagaioTema.Espaco.curto) {
                        Text(nota.start.comoCronometro)
                            .font(.caption.monospaced())
                            .foregroundStyle(PapagaioTema.textoSecundario)

                        Text(nota.texto.isEmpty ? "Marcador".localized : nota.texto)
                            .font(.caption)
                            .foregroundStyle(
                                nota.texto.isEmpty
                                    ? PapagaioTema.textoSecundario
                                    : PapagaioTema.texto
                            )
                            .lineLimit(2)

                        Spacer(minLength: 0)

                        Button {
                            gravador.removerNota(nota)
                        } label: {
                            Image(systemName: "trash")
                                .font(.caption2)
                                .foregroundStyle(PapagaioTema.textoSecundario)
                                .frame(width: 22, height: 22)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Apagar nota".localized)

                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: 120)
    }
}
