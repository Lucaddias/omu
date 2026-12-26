import PapagaioCore
import SwiftUI

/// A gravação no lugar da conversa: o orbe ouvindo de um lado e, do outro, as notas sempre prontas para receber
/// texto. No Mac se anota digitando, enquanto a reunião acontece.
struct GravacaoNoMac: View {
    let gravador: GravadorViewModel
    let aoPausar: () async -> Void
    let aoContinuar: () async -> Void
    let aoConcluir: () async -> Void
    let aoDescartar: () async -> Void
    let aoOcultar: () -> Void

    @Environment(\.altoDaJanela) private var alto
    @State private var concluindo = false

    private var captando: Bool { gravador.estado == .gravando }

    var body: some View {
        GeometryReader { area in
            if area.size.width >= 680 {
                HStack(spacing: 0) {
                    VStack(spacing: 0) {
                        cabecalho
                        palco(em: area.size)
                    }
                    .frame(maxWidth: .infinity)
                    NotasDaGravacaoNoMac(gravador: gravador)
                        .frame(width: min(340, area.size.width * 0.42))
                }
            } else {
                VStack(spacing: 0) {
                    cabecalho
                    palco(em: CGSize(width: area.size.width, height: area.size.height * 0.6))
                    NotasDaGravacaoNoMac(gravador: gravador).frame(height: area.size.height * 0.36)
                }
            }
        }
        .background(OmuTema.fundo.ignoresSafeArea())
        .background {
            Group {
                Button("") { concluir() }.keyboardShortcut(.return)
                Button("") { alternarPausa() }.keyboardShortcut("p", modifiers: [.command, .shift])
                Button("") { gravador.inserirMarcador() }.keyboardShortcut("k")
            }
            .opacity(0)
            .accessibilityHidden(true)
        }
    }

    private var cabecalho: some View {
        HStack {
            Button(action: aoOcultar) { icone("chevron.down") }
                .help("Ocultar. A gravação continua.".localized)
                .accessibilityLabel("Ocultar, a gravação continua".localized)
            Spacer()
            Label {
                Text(captando ? "Gravando".localized : "Pausado".localized)
                    .foregroundStyle(captando ? OmuTema.texto : OmuTema.textoSecundario)
            } icon: {
                Image(systemName: captando ? "record.circle.fill" : "pause.circle")
                    .foregroundStyle(captando ? OmuTema.gravar : OmuTema.textoSecundario)
            }
            .font(OmuTema.Tipo.destaque)
            Spacer()
            Menu {
                Button("Descartar gravação…".localized, systemImage: "trash", role: .destructive) { Task { await aoDescartar() } }
            } label: { icone("ellipsis") }
                .menuIndicator(.hidden)
                .help("Mais opções da gravação".localized)
        }
        .buttonStyle(.plain)
        .menuStyle(.button)
        .padding(.horizontal, OmuTema.Espaco.largo)
        .padding(.top, alto)
    }

    private func icone(_ nome: String) -> some View {
        Image(systemName: nome)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(OmuTema.texto)
            .frame(width: 32, height: 32)
            .glassEffect(.regular, in: Circle())
            .contentShape(Circle())
    }

    private func palco(em tamanho: CGSize) -> some View {
        VStack(spacing: OmuTema.Espaco.largo) {
            Spacer(minLength: 0)
            let diametro = max(90, min(210, tamanho.width * 0.42, tamanho.height * 0.36))
            OrbeDeVoz(medidor: gravador.medidorDaConversa, diametro: diametro, captando: captando, pausado: !captando)
                .padding(diametro * 0.16)
            RelogioDaGravacaoNoMac(gravador: gravador)
            CanaisDaGravacao(gravador: gravador)
            PreviaAoVivo(gravador: gravador)
                .frame(maxWidth: 420, minHeight: 60, maxHeight: 84, alignment: .top)
            Spacer(minLength: 0)
            controles
        }
        .padding(.horizontal, OmuTema.Espaco.secao)
        .padding(.bottom, OmuTema.Espaco.secao)
    }

    private var controles: some View {
        HStack(alignment: .top, spacing: 34) {
            controle(captando ? "Pausar".localized : "Retomar".localized, captando ? "pause.fill" : "play.fill", ajuda: "⇧⌘P", acao: alternarPausa)
            controle("Concluir".localized, "stop.fill", ajuda: "⌘⏎", principal: true, acao: concluir)
            controle("Marcar".localized, "bookmark", ajuda: "⌘K", acao: gravador.inserirMarcador)
        }
        .disabled(concluindo || gravador.finalizando)
        .opacity(concluindo || gravador.finalizando ? 0.4 : 1)
    }

    private func controle(
        _ titulo: String, _ simbolo: String, ajuda: String, principal: Bool = false, acao: @escaping () -> Void
    ) -> some View {
        Button(action: acao) {
            VStack(spacing: 6) {
                Image(systemName: simbolo)
                    .font(.system(size: 17, weight: .bold))
                    .contentTransition(.symbolEffect(.replace))
                    .foregroundStyle(principal ? .white : OmuTema.texto)
                    .frame(width: 52, height: 52)
                    .background(principal ? OmuTema.gravar : OmuTema.superficie, in: Circle())
                    .shadow(color: .black.opacity(principal ? 0.16 : 0.07), radius: 6, y: 2)
                Text(titulo).font(OmuTema.Tipo.nota.weight(.semibold)).foregroundStyle(OmuTema.texto)
            }
            .frame(minWidth: 64)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help("\(titulo) (\(ajuda))")
    }

    private func alternarPausa() {
        Task { captando ? await aoPausar() : await aoContinuar() }
    }

    private func concluir() {
        guard !concluindo, gravador.gravando, !gravador.finalizando else { return }
        concluindo = true
        Task {
            await aoConcluir()
            concluindo = false
        }
    }
}

private struct RelogioDaGravacaoNoMac: View {
    let gravador: GravadorViewModel

    var body: some View {
        Text(FormatadorDeTempo.relogio(TimeInterval(gravador.segundos)))
            .font(.system(size: 44, weight: .bold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(gravador.pausado ? OmuTema.textoSecundario : OmuTema.texto)
            .accessibilityLabel("Tempo de gravação".localized)
            .accessibilityValue(FormatadorDeTempo.falado(TimeInterval(gravador.segundos)))
    }
}

/// Os dois lados de uma chamada. Uma linha parada no microfone não pode parecer que a outra pessoa não está sendo
/// gravada.
private struct CanaisDaGravacao: View {
    let gravador: GravadorViewModel

    var body: some View {
        HStack(spacing: OmuTema.Espaco.secao) {
            Canal(titulo: "Microfone".localized, simbolo: "mic.fill", medidor: gravador.medidorDoMicrofone)
            Canal(titulo: "Som do Mac".localized, simbolo: "speaker.wave.2.fill", medidor: gravador.medidorDoSistema)
        }
        .opacity(gravador.pausado ? 0.45 : 1)
    }

    private struct Canal: View {
        let titulo: String
        let simbolo: String
        let medidor: MedidorDeVoz

        var body: some View {
            HStack(spacing: 7) {
                Image(systemName: simbolo).font(.system(size: 11, weight: .semibold))
                Text(titulo).font(OmuTema.Tipo.nota.weight(.medium))
                HStack(spacing: 2.5) {
                    ForEach(0..<5, id: \.self) { indice in
                        Capsule()
                            .fill(medidor.nivel > Float(indice) * 0.17 + 0.04 ? OmuTema.gravar : OmuTema.borda.opacity(0.7))
                            .frame(width: 3, height: 6 + CGFloat(indice) * 1.8)
                    }
                }
                .frame(height: 14, alignment: .bottom)
            }
            .foregroundStyle(OmuTema.textoSecundario)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(titulo)
            .accessibilityValue(medidor.nivel > 0.04 ? "com som".localized : "sem som".localized)
        }
    }
}

/// O que se ouviu nos últimos segundos. O texto de verdade é feito ao concluir.
struct PreviaAoVivo: View {
    let gravador: GravadorViewModel

    var body: some View {
        Text(Self.fim(de: gravador.previaDoMicrofone))
            .font(OmuTema.Tipo.leitura)
            .lineSpacing(3)
            .foregroundStyle(OmuTema.textoSecundario)
            .multilineTextAlignment(.center)
            .lineLimit(3)
            .textSelection(.enabled)
            .help("Prévia do microfone. A transcrição completa é feita ao concluir.".localized)
            .accessibilityLabel("Prévia do microfone".localized)
            .accessibilityValue(gravador.previaDoMicrofone)
    }

    /// As últimas palavras: cortado pelo sistema, o texto perderia o meio da frase.
    static func fim(de texto: String, palavras limite: Int = 24) -> String {
        let palavras = texto.split(separator: " ")
        return palavras.count <= limite ? texto : "…" + palavras.suffix(limite).joined(separator: " ")
    }
}

/// O campo fica embaixo e a lista cresce para cima, como numa conversa: o que se acabou de escrever está perto de
/// onde se escreve.
private struct NotasDaGravacaoNoMac: View {
    @Bindable var gravador: GravadorViewModel
    @FocusState private var escrevendo: Bool
    @State private var editando: UUID?
    @State private var textoEditado = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Notas".localized)
                .font(OmuTema.Tipo.secao)
                .foregroundStyle(OmuTema.texto)
                .padding(OmuTema.Espaco.largo)
            ScrollViewReader { rolagem in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: OmuTema.Espaco.medio) {
                        if gravador.notasDaGravacao.isEmpty {
                            Text("O que você escrever fica preso ao ponto do áudio. ⏎ guarda; vazio, marca o momento.".localized)
                                .font(OmuTema.Tipo.apoio)
                                .foregroundStyle(OmuTema.textoSecundario)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        ForEach(gravador.notasDaGravacao) { nota in linha(nota).id(nota.id) }
                    }
                    .padding(.horizontal, OmuTema.Espaco.largo)
                }
                .onChange(of: gravador.notasDaGravacao.last?.id) { _, ultima in
                    if let ultima { withAnimation(OmuTema.Movimento.padrao) { rolagem.scrollTo(ultima, anchor: .bottom) } }
                }
            }
            campo
        }
        .background(OmuTema.superficie.ignoresSafeArea())
        .overlay(alignment: .leading) { OmuTema.borda.opacity(0.5).frame(width: 0.5).ignoresSafeArea() }
        .onAppear { escrevendo = true }
    }

    private var campo: some View {
        HStack(alignment: .bottom, spacing: OmuTema.Espaco.curto) {
            TextField("Escreva o que importa".localized, text: $gravador.rascunhoDaNota, axis: .vertical)
                .textFieldStyle(.plain)
                .font(OmuTema.Tipo.leitura)
                .lineLimit(1...5)
                .focused($escrevendo)
                .onSubmit(guardar)
            Button("Importante".localized, systemImage: gravador.proximaNotaSeraCritica ? "exclamationmark.circle.fill" : "exclamationmark.circle") {
                gravador.proximaNotaSeraCritica.toggle()
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.plain)
            .foregroundStyle(gravador.proximaNotaSeraCritica ? OmuTema.aviso : OmuTema.textoSecundario)
            .help("Marcar a próxima nota como importante".localized)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(OmuTema.superficieSuave, in: .rect(cornerRadius: 18))
        .padding(OmuTema.Espaco.medio)
    }

    private func guardar() {
        if gravador.rascunhoDaNota.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            gravador.inserirMarcador()
        } else {
            gravador.adicionarNota()
        }
        escrevendo = true
    }

    private func linha(_ nota: NotaDaConversa) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: OmuTema.Espaco.medio) {
            Text(FormatadorDeTempo.relogio(nota.start))
                .font(OmuTema.Tipo.relogio.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(OmuTema.destaqueEscuro)
            if editando == nota.id {
                TextField("Nota".localized, text: $textoEditado, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(OmuTema.Tipo.leitura)
                    .onSubmit { gravador.editarNota(nota, texto: textoEditado); editando = nil; escrevendo = true }
                    .onExitCommand { editando = nil }
            } else {
                Text(nota.textoVisivel)
                    .font(OmuTema.Tipo.leitura)
                    .foregroundStyle(nota.semTexto ? OmuTema.textoSecundario : OmuTema.texto)
                    .fixedSize(horizontal: false, vertical: true)
                    .onTapGesture(count: 2) { editar(nota) }
            }
            Spacer(minLength: 0)
            if nota.critica {
                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(OmuTema.aviso)
                    .accessibilityLabel("Importante".localized)
            }
        }
        .contextMenu {
            Button("Editar".localized, systemImage: "pencil") { editar(nota) }
            Button("Apagar".localized, systemImage: "trash", role: .destructive) { gravador.removerNota(nota) }
        }
    }

    private func editar(_ nota: NotaDaConversa) {
        textoEditado = nota.semTexto ? "" : nota.texto
        editando = nota.id
    }
}
