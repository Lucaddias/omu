import PapagaioCore
import SwiftUI

/// A gravação sobre os outros programas: a mesma bola ouvindo, o tempo, e o campo para anotar sem sair da
/// reunião. O que aparece depende da largura: no mínimo, só a bola e os botões; com folga, também as notas.
struct PainelFlutuanteDeGravacao: View {
    @Bindable var gravador: GravadorViewModel
    let aoConcluir: () async -> Void
    let aoAbrirNoApp: () -> Void
    /// Só pelo botão: adivinhar pelo arrasto atrapalhava quem só queria mudar o painel de lugar.
    let aoAlternarTamanho: () -> Void

    @State private var largura: CGFloat = 0
    @FocusState private var escrevendo: Bool

    private var comNota: Bool { largura >= 300 }
    private var comLista: Bool { largura >= 440 && !gravador.notasDaGravacao.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: OmuTema.Espaco.medio) {
            transporte
            if comNota { campo }
            if comLista { lista }
        }
        .padding(.horizontal, OmuTema.Espaco.largo)
        .padding(.vertical, OmuTema.Espaco.medio)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: comLista ? .top : .center)
        .background(OmuTema.fundo)
        // A barra de título é invisível, mas ainda reserva o lugar dela.
        .ignoresSafeArea()
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { largura = $0 }
        .animation(OmuTema.Movimento.rapido, value: comNota)
        .animation(OmuTema.Movimento.rapido, value: comLista)
    }

    private var transporte: some View {
        HStack(spacing: 10) {
            Button(action: aoAbrirNoApp) {
                OrbeDeVoz(
                    medidor: gravador.medidorDaConversa, diametro: 30, captando: !gravador.pausado, pausado: gravador.pausado
                )
                .frame(width: 42, height: 42)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Abrir no app".localized)
            .accessibilityLabel("Abrir no app".localized)

            VStack(alignment: .leading, spacing: 0) {
                Text(FormatadorDeTempo.relogio(TimeInterval(gravador.segundos)))
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(OmuTema.texto)
                Text(gravador.pausado ? "Pausado".localized : "Gravando".localized)
                    .font(OmuTema.Tipo.selo)
                    .foregroundStyle(OmuTema.textoSecundario)
            }
            .fixedSize()
            Spacer(minLength: 0)
            botao(gravador.pausado ? "play.fill" : "pause.fill", gravador.pausado ? "Retomar".localized : "Pausar".localized) {
                Task { gravador.pausado ? await gravador.continuar() : await gravador.pausar() }
            }
            .disabled(!gravador.gravando || gravador.finalizando)
            botao("stop.fill", "Concluir".localized, principal: true) { Task { await aoConcluir() } }
                .disabled(!gravador.gravando || gravador.finalizando)
            botao(
                comNota ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                comNota ? "Diminuir".localized : "Mostrar as notas".localized, acao: aoAlternarTamanho
            )
        }
    }

    private func botao(_ simbolo: String, _ ajuda: String, principal: Bool = false, acao: @escaping () -> Void) -> some View {
        Button(action: acao) {
            Image(systemName: simbolo)
                .font(.system(size: 12, weight: .bold))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(principal ? .white : OmuTema.texto)
                .frame(width: 32, height: 32)
                .background(principal ? OmuTema.gravar : OmuTema.superficie, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(ajuda)
        .accessibilityLabel(ajuda)
    }

    private var campo: some View {
        TextField("Escreva o que importa".localized, text: $gravador.rascunhoDaNota, axis: .vertical)
            .textFieldStyle(.plain)
            .font(OmuTema.Tipo.apoio)
            .lineLimit(1...4)
            .focused($escrevendo)
            .onSubmit(guardar)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(OmuTema.superficieSuave, in: .rect(cornerRadius: 17))
            .help("⏎ guarda. Vazio, marca o momento.".localized)
    }

    private func guardar() {
        if gravador.rascunhoDaNota.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            gravador.inserirMarcador()
        } else {
            gravador.adicionarNota()
        }
        escrevendo = true
    }

    /// As mais novas em cima: durante a reunião, importa conferir o que se acabou de escrever.
    private var lista: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 7) {
                ForEach(gravador.notasDaGravacao.reversed()) { nota in
                    HStack(alignment: .firstTextBaseline, spacing: OmuTema.Espaco.curto) {
                        Text(FormatadorDeTempo.relogio(nota.start))
                            .font(OmuTema.Tipo.relogio.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(OmuTema.destaqueEscuro)
                        Text(nota.textoVisivel)
                            .font(OmuTema.Tipo.apoio)
                            .foregroundStyle(nota.semTexto ? OmuTema.textoSecundario : OmuTema.texto)
                            .lineLimit(2)
                        Spacer(minLength: 0)
                    }
                    .contextMenu {
                        Button("Apagar".localized, systemImage: "trash", role: .destructive) { gravador.removerNota(nota) }
                    }
                }
            }
        }
        .scrollIndicators(.never)
    }
}
