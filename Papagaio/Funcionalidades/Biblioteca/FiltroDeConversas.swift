import SwiftUI

enum FiltroDaBiblioteca: String, CaseIterable, Identifiable {
    case todas = "Todas"
    case pastas = "Pastas"

    var id: Self { self }

    var titulo: String {
        rawValue.localized
    }

    var simbolo: String {
        switch self {
        case .todas: "tray.full"
        case .pastas: "folder"
        }
    }
}

struct FiltroDeConversas: View {
    @Binding var selecionado: FiltroDaBiblioteca
    @Binding var pastaSelecionada: String?
    @Binding var atalhoSelecionado: AtalhoDaBiblioteca?
    let aoLimparAtalhoVisual: () -> Void
    var compacto = false
    /// Só o glifo, sem o texto — a pastilha vira um botão redondo pequeno, e o nome do filtro passa a
    /// viver só no `.help()` (tooltip ao passar o mouse).
    var somenteIcone = false

    var body: some View {
        HStack(spacing: PapagaioTema.Espaco.curto) {
            ForEach(FiltroDaBiblioteca.allCases) { filtro in
                // Sem `Button`, e com `onTapGesture` na pastilha.
                PastilhaDeFiltro(
                    filtro: filtro,
                    selecionada: selecionado == filtro,
                    compacto: compacto,
                    somenteIcone: somenteIcone
                )
                .contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(.snappy(duration: 0.18)) {
                        selecionado = filtro
                        pastaSelecionada = nil
                        atalhoSelecionado = nil
                        aoLimparAtalhoVisual()
                    }
                }
                .help(filtro.titulo)
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("Mostrar %@".localized(filtro.titulo.localizedLowercase))
                .accessibilityAddTraits(selecionado == filtro ? [.isSelected] : [])
            }
        }
    }
}

/// O filtro era texto solto: só o glifo e as letras respondiam ao clique, e o espaço entre eles não. Como
/// pastilha, a área clicável é o retângulo inteiro — e o estado selecionado deixa de depender só da
/// cor da fonte, que some em tela clara.
private struct PastilhaDeFiltro: View {
    let filtro: FiltroDaBiblioteca
    let selecionada: Bool
    let compacto: Bool
    var somenteIcone: Bool = false
    @State private var pairando = false

    /// Resolva as dimensões antes de chamar frame para evitar falhas de inferência com ternários
    /// aninhados.
    private var alturaDaPastilha: CGFloat { compacto ? 36 : PapagaioTema.Altura.compacta }
    private var larguraMinima: CGFloat { somenteIcone ? alturaDaPastilha : 0 }
    private var paddingHorizontal: CGFloat {
        if somenteIcone || compacto { return PapagaioTema.Espaco.curto }
        return PapagaioTema.Espaco.medio
    }

    var body: some View {
        conteudo
            .font((compacto ? Font.caption : Font.callout).weight(.semibold))
            .foregroundStyle(corDoTexto)
            .padding(.horizontal, paddingHorizontal)
            // Não existe `.frame(minWidth:height:)` — mesmo ajuste feito em
            // `AtalhosDaBiblioteca.BotaoTextualDeAtalhoDaBiblioteca`.
            .frame(minWidth: larguraMinima, minHeight: alturaDaPastilha, maxHeight: alturaDaPastilha)
            .background(fundo, in: Capsule())
            .overlay {
                Capsule().stroke(
                    selecionada
                        ? PapagaioTema.destaque.opacity(0.58)
                        : PapagaioTema.borda.opacity(pairando ? 1 : 0.76),
                    lineWidth: 1
                )
            }
            // Com isto o texto nunca encolhe; quem cede espaço numa janela estreita é o rótulo inteiro
            // sumindo (`somenteIcone`), decidido por `BibliotecaHomeView.filtrosEPastas`.
            .fixedSize()
            // A forma de clique é o retângulo inteiro da pastilha. O sintoma trocava de lado junto com a
            // seleção, o que fazia parecer que só um dos dois botões estava quebrado.
            .contentShape(Rectangle())
            .onHover { pairando = $0 }
            .animation(.easeOut(duration: 0.14), value: pairando)
            .animation(.easeOut(duration: 0.14), value: selecionada)
    }

    /// Ícone sozinho no modo compacto — o nome do filtro continua acessível pelo `.help(filtro.rawValue)`
    /// aplicado em `FiltroDeConversas`, que vira o tooltip ao passar o mouse.
    @ViewBuilder
    private var conteudo: some View {
        if somenteIcone {
            Image(systemName: filtro.simbolo)
        } else {
            Label(filtro.titulo, systemImage: filtro.simbolo)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
    }

    private var corDoTexto: Color {
        selecionada || pairando ? PapagaioTema.destaqueEscuro : PapagaioTema.textoSecundario
    }

    private var fundo: Color {
        if selecionada { return PapagaioTema.destaque.opacity(0.14) }
        // `superficie` com opacidade quase nula, e não `.clear`: visualmente é a mesma coisa, mas é uma
        // cor desenhada — e cor desenhada recebe clique.
        return pairando ? PapagaioTema.superficie : PapagaioTema.superficie.opacity(0.001)
    }
}
