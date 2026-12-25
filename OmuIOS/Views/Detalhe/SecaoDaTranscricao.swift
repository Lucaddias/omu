import PapagaioCore
import SwiftUI
import UIKit

/// As falas, uma embaixo da outra. Os filhos vão soltos para a pilha
/// preguiçosa da tela: só o que está à vista existe.
struct SecaoDaTranscricao: View {
    let modelo: ModeloDoDetalhe

    var body: some View {
        if modelo.carga == .carregando {
            Esqueleto(linhas: 9).paginaDoDetalhe()
        } else if modelo.transcricao.falas.isEmpty {
            SituacaoNaSecao(modelo: modelo).paginaDoDetalhe()
        } else {
            if modelo.situacao.pedeAtencao, !modelo.situacao.ehDoResumo {
                SituacaoNaSecao(modelo: modelo).paginaDoDetalhe()
            }
            if !modelo.transcricao.vozes.isEmpty { VozesDaTranscricao(modelo: modelo) }
            ForEach(modelo.transcricao.falas) { fala in
                LinhaDaFala(
                    modelo: modelo,
                    fala: fala,
                    nome: fala.voz.map(modelo.vozes.nome(de:)),
                    notas: modelo.notasPorFala[fala.id] ?? [],
                    faixas: modelo.busca.faixas[.fala(fala.id)] ?? [],
                    atual: modelo.busca.faixaAtual(em: .fala(fala.id)),
                    marca: modelo.escuta.marca(de: fala.id)
                )
            }
        }
    }
}

/// Quem está na conversa, com a cor de cada um, e a porta para dar nomes.
private struct VozesDaTranscricao: View {
    let modelo: ModeloDoDetalhe
    @State private var nomeando = false

    private var podeNomear: Bool {
        modelo.podeEditar && modelo.transcricao.vozes.contains(where: \.renomeavel)
    }

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: OmuIOSTema.Espaco.largo) {
                ForEach(modelo.transcricao.vozes) { voz in
                    HStack(spacing: 6) {
                        Circle().fill(voz.cor).frame(width: 8, height: 8)
                        Text(modelo.vozes.nome(de: voz))
                            .font(.subheadline)
                            .foregroundStyle(OmuIOSTema.textoSecundario)
                    }
                }
                if podeNomear {
                    Button("Nomear") { nomeando = true }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(OmuIOSTema.destaqueEscuro)
                        .frame(minHeight: OmuIOSTema.alvoDeToque)
                        .contentShape(.rect)
                        .accessibilityLabel("Dar nome às vozes")
                }
            }
            .padding(.horizontal, OmuIOSTema.Espaco.pagina)
        }
        .scrollIndicators(.hidden)
        .larguraDeLeitura()
        .padding(.top, OmuIOSTema.Espaco.minimo)
        .sheet(isPresented: $nomeando) { QuemEQuemIOS(modelo: modelo) }
    }
}

/// Uma fala. Lê só a própria marca: as outras não se redesenham quando esta
/// avança.
struct LinhaDaFala: View {
    let modelo: ModeloDoDetalhe
    let fala: FalaIOS
    let nome: String?
    let notas: [NotaDaConversa]
    let faixas: [Range<Int>]
    let atual: Range<Int>?
    let marca: EscutaDaConversa.Marca

    private var temAudio: Bool { modelo.escuta.audio == .pronto }

    var body: some View {
        VStack(alignment: .leading, spacing: OmuIOSTema.Espaco.minimo) {
            cabecalho
            Text(TextoMarcado.montar(
                fala.texto, faixas: faixas, atual: atual,
                palavra: marca.palavra.map { fala.palavras[$0].faixa }
            ))
            .font(.body)
            .lineSpacing(4)
            .foregroundStyle(OmuIOSTema.texto)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            ForEach(notas) { NotaNaFala(nota: $0) }
        }
        .padding(.horizontal, OmuIOSTema.Espaco.pagina)
        .padding(.top, fala.abreTurno ? OmuIOSTema.Espaco.largo : OmuIOSTema.Espaco.curto)
        .padding(.bottom, OmuIOSTema.Espaco.curto)
        .overlay(alignment: .leading) { barraLateral }
        .larguraDeLeitura()
        .contentShape(.rect)
        .onTapGesture(perform: posicionar)
        .contextMenu { acoes }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(rotuloFalado)
        .accessibilityAddTraits(marca.ativa ? [.isStaticText, .isSelected] : .isStaticText)
        .accessibilityHint(temAudio ? "Leva o áudio até aqui" : "")
        .accessibilityActions { acoesFaladas }
    }

    private var cabecalho: some View {
        HStack(alignment: .firstTextBaseline, spacing: OmuIOSTema.Espaco.curto) {
            if fala.abreTurno, let nome, let voz = fala.voz {
                Text(nome)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(voz.cor)
            }
            Text(FormatadorDeTempoIOS.relogio(fala.inicio))
                .font(.system(.footnote, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(OmuIOSTema.textoSecundario)
        }
    }

    private var barraLateral: some View {
        Capsule()
            .fill(OmuIOSTema.destaqueEscuro)
            .frame(width: 3)
            .padding(.leading, OmuIOSTema.Espaco.curto)
            .padding(.top, fala.abreTurno ? OmuIOSTema.Espaco.largo : OmuIOSTema.Espaco.curto)
            .padding(.bottom, OmuIOSTema.Espaco.curto)
            .opacity(marca.ativa ? 1 : 0)
            .animation(OmuIOSTema.Movimento.rapido, value: marca.ativa)
    }

    private func posicionar() {
        guard temAudio else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        modelo.posicionar(em: fala)
    }

    @ViewBuilder
    private var acoes: some View {
        if temAudio {
            Button("Ouvir daqui", systemImage: "play") { modelo.ouvir(fala) }
        }
        Button("Copiar", systemImage: "doc.on.doc") { UIPasteboard.general.string = fala.texto }
        if modelo.podeEditar {
            Button("Anotar aqui", systemImage: "square.and.pencil") { modelo.anotar(fala) }
        }
        ShareLink(item: citada) { Label("Compartilhar", systemImage: "square.and.arrow.up") }
    }

    @ViewBuilder
    private var acoesFaladas: some View {
        if temAudio { Button("Ouvir daqui") { modelo.ouvir(fala) } }
        if modelo.podeEditar { Button("Anotar") { modelo.anotar(fala) } }
        Button("Copiar") { UIPasteboard.general.string = fala.texto }
    }

    /// Fora do app, a frase precisa dizer de quem é e de quando.
    private var citada: String {
        let origem = [nome, FormatadorDeTempoIOS.relogio(fala.inicio)].compactMap { $0 }.joined(separator: ", ")
        return "“\(fala.texto)”\n\(origem) · \(modelo.titulo)"
    }

    private var rotuloFalado: String {
        var partes = [nome, FormatadorDeTempoIOS.falado(fala.inicio)].compactMap { $0 }.joined(separator: ", ")
        for parte in [fala.texto] + notas.map(\.tituloFalado) {
            // Quem já termina com ponto não ganha outro: seria uma pausa dobrada.
            partes += partes.last.map { ".?!…".contains($0) } == true ? " " : ". "
            partes += parte
        }
        return partes
    }
}

/// A nota no lugar em que foi feita.
private struct NotaNaFala: View {
    let nota: NotaDaConversa

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: OmuIOSTema.Espaco.curto) {
            Image(systemName: nota.simbolo)
                .imageScale(.small)
                .foregroundStyle(nota.critica ? OmuIOSTema.aviso : OmuIOSTema.destaqueEscuro)
            Text(nota.textoVisivel)
                .foregroundStyle(OmuIOSTema.textoSecundario)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.footnote.weight(.medium))
        .padding(.horizontal, OmuIOSTema.Espaco.medio)
        .padding(.vertical, OmuIOSTema.Espaco.curto)
        .background(OmuIOSTema.superficieSuave, in: .rect(cornerRadius: OmuIOSTema.Raio.controle))
        .padding(.top, OmuIOSTema.Espaco.minimo)
    }
}

extension NotaDaConversa {
    var textoVisivel: String { texto.isEmpty ? "Momento marcado" : texto }
    var simbolo: String {
        if critica { return "exclamationmark.circle.fill" }
        return texto.isEmpty || tipo == .marcador ? "bookmark.fill" : "note.text"
    }
    var tituloFalado: String { "\(critica ? "Nota importante" : "Nota"): \(textoVisivel)" }
}

extension VozDaConversa {
    var cor: Color { OmuIOSTema.vozes[ordem % OmuIOSTema.vozes.count] }
}

extension View {
    /// Margem e largura do que não é linha de fala.
    func paginaDoDetalhe() -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, OmuIOSTema.Espaco.pagina)
            .padding(.top, OmuIOSTema.Espaco.pagina)
            .larguraDeLeitura()
    }
}
