import PapagaioCore
import SwiftUI

/// As falas, uma embaixo da outra. Os filhos vão soltos para a pilha
/// preguiçosa da tela: só o que está à vista existe.
struct SecaoDaTranscricao: View {
    let modelo: ModeloDoDetalhe
    /// Dos Ajustes do Mac: trocar lá redesenha a conversa aberta.
    @AppStorage("mostrarPorcentagemConfianca") private var comPorcentagem = true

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
                    marca: modelo.escuta.marca(de: fala.id),
                    comPorcentagem: comPorcentagem,
                    corrigindo: modelo.emCorrecao == fala.id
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
            HStack(spacing: OmuTema.Espaco.largo) {
                ForEach(modelo.transcricao.vozes) { voz in
                    HStack(spacing: 6) {
                        Circle().fill(voz.cor).frame(width: 8, height: 8)
                        Text(modelo.vozes.nome(de: voz))
                            .font(OmuTema.Tipo.apoio)
                            .foregroundStyle(OmuTema.textoSecundario)
                    }
                }
                if podeNomear {
                    Button("Nomear") { nomeando = true }
                        .font(OmuTema.Tipo.apoio.weight(.semibold))
                        .foregroundStyle(OmuTema.destaqueEscuro)
                        .frame(minHeight: OmuTema.alvoDeToque)
                        .contentShape(.rect)
                        .buttonStyle(.plain)
                        .accessibilityLabel("Dar nome às vozes")
                }
            }
            .padding(.horizontal, OmuTema.Espaco.pagina)
        }
        .scrollIndicators(.hidden)
        .larguraDeLeitura()
        .padding(.top, OmuTema.Espaco.minimo)
        .sheet(isPresented: $nomeando) { QuemEQuem(modelo: modelo) }
    }
}

/// Uma fala. Lê só a própria marca: as outras não se redesenham quando esta
/// avança.
struct LinhaDaFala: View {
    let modelo: ModeloDoDetalhe
    let fala: FalaParaLer
    let nome: String?
    let notas: [NotaDaConversa]
    let faixas: [Range<Int>]
    let atual: Range<Int>?
    let marca: EscutaDaConversa.Marca
    let comPorcentagem: Bool
    let corrigindo: Bool
    #if os(macOS)
    @State private var comPonteiro = false
    #endif

    private var temAudio: Bool { modelo.escuta.audio == .pronto }

    var body: some View {
        if corrigindo {
            CorrecaoNaFala(modelo: modelo, cabecalho: { cabecalho })
        } else {
            leitura
        }
    }

    private var leitura: some View {
        VStack(alignment: .leading, spacing: OmuTema.Espaco.minimo) {
            cabecalho
                #if os(macOS)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
                .onTapGesture(perform: posicionar)
                #endif
            Text(TextoMarcado.montar(
                fala.texto, faixas: faixas, atual: atual,
                palavra: marca.palavra.map { fala.palavras[$0].faixa },
                duvidosas: modelo.destacaDuvidas ? fala.duvidosas : []
            ))
            .font(OmuTema.Tipo.leitura)
            .lineSpacing(4)
            .foregroundStyle(OmuTema.texto)
            #if os(macOS)
            .aoClicarNaLetra { letra in posicionar(naLetra: letra) }
            #endif
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            ForEach(notas) { NotaNaFala(nota: $0) }
        }
        .padding(.horizontal, OmuTema.Espaco.pagina)
        .padding(.top, fala.abreTurno ? OmuTema.Espaco.largo : OmuTema.Espaco.curto)
        .padding(.bottom, OmuTema.Espaco.curto)
        .overlay(alignment: .leading) { barraLateral }
        .larguraDeLeitura()
        .contentShape(.rect)
        #if os(macOS)
        .overlay(alignment: .topTrailing) { if comPonteiro { aoPassarOPonteiro } }
        .onHover { comPonteiro = $0 }
        #else
        .onTapGesture(perform: posicionar)
        #endif
        .contextMenu { acoes }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(rotuloFalado)
        .accessibilityAddTraits(marca.ativa ? [.isStaticText, .isSelected] : .isStaticText)
        .accessibilityHint(temAudio ? "Leva o áudio até aqui".localized : "")
        .accessibilityActions { acoesFaladas }
    }

    private var cabecalho: some View {
        HStack(alignment: .firstTextBaseline, spacing: OmuTema.Espaco.curto) {
            if fala.abreTurno, let nome, let voz = fala.voz {
                Text(nome)
                    .font(OmuTema.Tipo.apoio.weight(.semibold))
                    .foregroundStyle(voz.cor)
            }
            Text(FormatadorDeTempo.relogio(fala.inicio))
                .font(OmuTema.Tipo.relogio)
                .monospacedDigit()
                .foregroundStyle(OmuTema.textoSecundario)
            if modelo.destacaDuvidas, comPorcentagem, let confianca = fala.confianca {
                Text(Double(confianca).formatted(.percent.precision(.fractionLength(0)).locale(FormatadorDeTempo.locale)))
                    .font(OmuTema.Tipo.relogio.weight(.semibold))
                    .foregroundStyle(confianca < 0.6 ? OmuTema.aviso : OmuTema.textoSecundario)
                    .accessibilityHidden(true)
            }
        }
    }

    #if os(macOS)
    /// O que se faz com a fala. Sobre o texto, o botão direito abre o menu do sistema, para copiar e procurar.
    private var aoPassarOPonteiro: some View {
        HStack(spacing: 0) {
            if temAudio { botao("play.fill", "Ouvir daqui".localized) { modelo.ouvir(fala) } }
            if modelo.podeCorrigir { botao("pencil", "Corrigir o texto".localized) { modelo.corrigir(fala) } }
            if modelo.podeEditar { botao("square.and.pencil", "Anotar aqui".localized) { modelo.anotar(fala) } }
            botao("doc.on.doc", "Copiar a fala".localized) { Plataforma.copiar(fala.texto) }
        }
        .padding(.horizontal, 4)
        .background(OmuTema.superficie, in: Capsule())
        .shadow(color: .black.opacity(0.12), radius: 4, y: 1)
        .padding(.trailing, OmuTema.Espaco.largo)
        .padding(.top, fala.abreTurno ? OmuTema.Espaco.curto : 0)
        .larguraDeLeitura(alinhada: .trailing)
        .accessibilityHidden(true)
    }

    private func botao(_ simbolo: String, _ ajuda: String, acao: @escaping () -> Void) -> some View {
        Button(action: acao) {
            Image(systemName: simbolo)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(OmuTema.destaqueEscuro)
                .frame(width: 28, height: 26)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(ajuda)
    }
    #endif

    private var barraLateral: some View {
        Capsule()
            .fill(OmuTema.destaqueEscuro)
            .frame(width: 3)
            .padding(.leading, OmuTema.Espaco.curto)
            .padding(.top, fala.abreTurno ? OmuTema.Espaco.largo : OmuTema.Espaco.curto)
            .padding(.bottom, OmuTema.Espaco.curto)
            .opacity(marca.ativa ? 1 : 0)
            .animation(OmuTema.Movimento.rapido, value: marca.ativa)
    }

    private func posicionar() {
        guard temAudio else { return }
        Plataforma.confirmarEscolha()
        modelo.posicionar(em: fala)
    }

    /// Com o ponteiro dá para acertar a palavra, e o áudio vai direto a ela.
    private func posicionar(naLetra letra: Int) {
        guard temAudio else { return }
        let byte = fala.texto.utf16.index(fala.texto.startIndex, offsetBy: letra, limitedBy: fala.texto.endIndex)
            .map { fala.texto.utf8.distance(from: fala.texto.startIndex, to: $0) }
        guard let byte, let palavra = fala.palavras.last(where: { $0.faixa.lowerBound <= byte }) else { return posicionar() }
        modelo.posicionar(em: fala, instante: palavra.inicio)
    }

    @ViewBuilder
    private var acoes: some View {
        if temAudio {
            Button("Ouvir daqui", systemImage: "play") { modelo.ouvir(fala) }
        }
        Button("Copiar", systemImage: "doc.on.doc") { Plataforma.copiar(fala.texto) }
        if modelo.podeCorrigir {
            Button("Corrigir o texto…".localized, systemImage: "pencil") { modelo.corrigir(fala) }
        }
        if modelo.podeEditar {
            Button("Anotar aqui", systemImage: "square.and.pencil") { modelo.anotar(fala) }
        }
        ShareLink(item: citada) { Label("Compartilhar", systemImage: "square.and.arrow.up") }
    }

    @ViewBuilder
    private var acoesFaladas: some View {
        if temAudio { Button("Ouvir daqui") { modelo.ouvir(fala) } }
        if modelo.podeCorrigir { Button("Corrigir o texto".localized) { modelo.corrigir(fala) } }
        if modelo.podeEditar { Button("Anotar") { modelo.anotar(fala) } }
        Button("Copiar") { Plataforma.copiar(fala.texto) }
    }

    /// Fora do app, a frase precisa dizer de quem é e de quando.
    private var citada: String {
        let origem = [nome, FormatadorDeTempo.relogio(fala.inicio)].compactMap { $0 }.joined(separator: ", ")
        return "“\(fala.texto)”\n\(origem) · \(modelo.titulo)"
    }

    private var rotuloFalado: String {
        var partes = [nome, FormatadorDeTempo.falado(fala.inicio)].compactMap { $0 }.joined(separator: ", ")
        for parte in [fala.texto] + notas.map(\.tituloFalado) {
            // Quem já termina com ponto não ganha outro: seria uma pausa dobrada.
            partes += partes.last.map { ".?!…".contains($0) } == true ? " " : ". "
            partes += parte
        }
        return partes
    }
}

/// O parágrafo aberto para corrigir, no lugar em que estava.
private struct CorrecaoNaFala<Cabecalho: View>: View {
    @Bindable var modelo: ModeloDoDetalhe
    @ViewBuilder let cabecalho: () -> Cabecalho
    @FocusState private var escrevendo: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: OmuTema.Espaco.curto) {
            cabecalho()
            TextField("Texto".localized, text: $modelo.textoEmCorrecao, axis: .vertical)
                .textFieldStyle(.plain)
                .font(OmuTema.Tipo.leitura)
                .lineSpacing(4)
                .focused($escrevendo)
                .onSubmit(modelo.guardarCorrecao)
                #if os(macOS)
                .onExitCommand(perform: modelo.desistirDaCorrecao)
                #endif
                .padding(OmuTema.Espaco.medio)
                .background(OmuTema.superficie, in: .rect(cornerRadius: OmuTema.Raio.controle))
                .overlay {
                    RoundedRectangle(cornerRadius: OmuTema.Raio.controle, style: .continuous)
                        .strokeBorder(OmuTema.destaque.opacity(0.7), lineWidth: 1.5)
                }
            HStack(spacing: OmuTema.Espaco.curto) {
                Button("Salvar".localized, action: modelo.guardarCorrecao).buttonStyle(.omuSecundario)
                Button("Cancelar".localized, role: .cancel, action: modelo.desistirDaCorrecao)
                    .buttonStyle(.plain)
                    .font(OmuTema.Tipo.apoio.weight(.semibold))
                    .foregroundStyle(OmuTema.textoSecundario)
                    .padding(.horizontal, OmuTema.Espaco.curto)
                    .frame(minHeight: OmuTema.alvoDeToque)
            }
        }
        .padding(.horizontal, OmuTema.Espaco.pagina)
        .padding(.vertical, OmuTema.Espaco.medio)
        .larguraDeLeitura()
        .onAppear { escrevendo = true }
    }
}

/// A nota no lugar em que foi feita.
private struct NotaNaFala: View {
    let nota: NotaDaConversa

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: OmuTema.Espaco.curto) {
            Image(systemName: nota.simbolo)
                .imageScale(.small)
                .foregroundStyle(nota.critica ? OmuTema.aviso : OmuTema.destaqueEscuro)
            Text(nota.textoVisivel)
                .foregroundStyle(OmuTema.textoSecundario)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(OmuTema.Tipo.nota.weight(.medium))
        .padding(.horizontal, OmuTema.Espaco.medio)
        .padding(.vertical, OmuTema.Espaco.curto)
        .background(OmuTema.superficieSuave, in: .rect(cornerRadius: OmuTema.Raio.controle))
        .padding(.top, OmuTema.Espaco.minimo)
    }
}

extension NotaDaConversa {
    /// Só o ponto do áudio. O Mac já gravou marcadores com a palavra "Marcador" no lugar do vazio.
    var semTexto: Bool { texto.isEmpty || (tipo == .marcador && ["Marcador", "Marker"].contains(texto)) }
    var textoVisivel: String { semTexto ? "Momento marcado".localized : texto }
    var simbolo: String {
        if critica { return "exclamationmark.circle.fill" }
        return semTexto || tipo == .marcador ? "bookmark.fill" : "note.text"
    }
    var tituloFalado: String { "\(critica ? "Nota importante".localized : "Nota".localized): \(textoVisivel)" }
}

extension VozDaConversa {
    var cor: Color { OmuTema.vozes[ordem % OmuTema.vozes.count] }
}

extension View {
    /// Margem e largura do que não é linha de fala.
    func paginaDoDetalhe() -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, OmuTema.Espaco.pagina)
            .padding(.top, OmuTema.Espaco.pagina)
            .larguraDeLeitura()
    }
}
