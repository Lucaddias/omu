import SwiftUI

/// Ditar uma nota: o que se fala vai aparecendo no campo e, ao parar, o modelo do Mac acerta o texto.
struct DitadoNasNotas: View {
    let modelo: ModeloDoDetalhe
    let loja: LojaDoMac

    @State private var ditado = DitadoDeNota()
    /// O que já estava escrito quando a pessoa começou a falar.
    @State private var antes = ""
    @State private var ultimoEscrito: String?
    @State private var tarefa: Task<Void, Never>?

    private var desabilitado: Bool {
        ditado.estado == .transcrevendo || ditado.iniciando || (loja.gravando && !ditado.gravando)
    }

    private var ajuda: String {
        if loja.gravando && !ditado.gravando {
            return "Finalize a gravação em andamento antes de ditar.".localized
        }
        return ditado.gravando ? "Parar de ditar".localized : "Ditar a nota".localized
    }

    var body: some View {
        Button(action: alternar) {
            Group {
                if ditado.estado == .transcrevendo {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: ditado.gravando ? "stop.circle.fill" : "mic")
                        .font(.system(size: 14, weight: .semibold))
                        .contentTransition(.symbolEffect(.replace))
                }
            }
            .foregroundStyle(ditado.gravando ? OmuTema.gravar : OmuTema.destaqueEscuro)
            .frame(width: OmuTema.alvoDeToque, height: OmuTema.alvoDeToque)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(desabilitado)
        .help(ajuda)
        .accessibilityLabel(ajuda)
        .onChange(of: ditado.textoParcial) { _, parcial in
            if ditado.gravando, !parcial.isEmpty, modelo.notas.rascunho == ultimoEscrito {
                escrever(parcial)
            }
        }
        .onChange(of: ditado.estado) { _, estado in
            if case let .falhou(motivo) = estado { loja.avisos.erro(motivo) }
        }
        .onChange(of: loja.gravando) { _, gravando in
            guard gravando else { return }
            cancelar()
        }
        .onDisappear(perform: cancelar)
    }

    private func cancelar() {
        tarefa?.cancel()
        tarefa = nil
        ditado.cancelar()
        ultimoEscrito = nil
    }

    private func alternar() {
        guard ditado.gravando else {
            guard !loja.gravando else { return }
            tarefa?.cancel()
            ditado.limparFalha()
            // O que estivesse tocando entraria na nota.
            modelo.escuta.pausar()
            antes = modelo.notas.rascunho
            ultimoEscrito = antes
            tarefa = Task {
                await ditado.iniciar()
                tarefa = nil
            }
            return
        }
        let rascunhoAoParar = modelo.notas.rascunho
        let geracaoAoParar = modelo.notas.geracao
        tarefa?.cancel()
        tarefa = Task {
            defer { tarefa = nil }
            let texto = await ditado.concluir(transcrever: loja.biblioteca.transcreverDitado)
            guard !Task.isCancelled,
                  let texto,
                  modelo.notas.rascunho == rascunhoAoParar,
                  modelo.notas.geracao == geracaoAoParar
            else { return }
            escrever(texto)
        }
    }

    private func escrever(_ falado: String) {
        let comeco = antes.trimmingCharacters(in: .whitespacesAndNewlines)
        let novo = comeco.isEmpty ? falado : "\(comeco) \(falado)"
        modelo.notas.rascunho = novo
        ultimoEscrito = novo
    }
}
