import SwiftUI

enum PoseDoPapagaio { case falando, descansando, contente, procurando }

/// Tela sem conteúdo, com o papagaio: diz por quê e o que fazer. A pose muda
/// com a situação.
struct VazioComPapagaioIOS<Acoes: View>: View {
    let pose: PoseDoPapagaio
    let titulo: String
    let mensagem: String
    var altura: CGFloat = 112
    @ViewBuilder var acoes: () -> Acoes

    @Environment(\.dynamicTypeSize) private var tamanhoDoTexto
    @Environment(\.verticalSizeClass) private var alturaDaTela

    /// Deitado não cabe empilhado: o papagaio vai para o lado.
    private var deitado: Bool { alturaDaTela == .compact }

    var body: some View {
        let disposicao = deitado
            ? AnyLayout(HStackLayout(spacing: OmuIOSTema.Espaco.amplo))
            : AnyLayout(VStackLayout(spacing: OmuIOSTema.Espaco.pagina))
        disposicao {
            // Com texto enorme, o desenho cede o lugar às palavras.
            if !tamanhoDoTexto.isAccessibilitySize {
                PapagaioVivoIOS(pose: pose).frame(height: altura)
            }
            VStack(alignment: deitado ? .leading : .center, spacing: OmuIOSTema.Espaco.pagina) {
                VStack(alignment: deitado ? .leading : .center, spacing: OmuIOSTema.Espaco.curto) {
                    Text(titulo)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(OmuIOSTema.texto)
                        .accessibilityAddTraits(.isHeader)
                    Text(mensagem)
                        .font(.subheadline)
                        .foregroundStyle(OmuIOSTema.textoSecundario)
                }
                .multilineTextAlignment(deitado ? .leading : .center)
                .fixedSize(horizontal: false, vertical: true)
                acoes()
            }
        }
        .padding(.horizontal, OmuIOSTema.Espaco.curto)
        .padding(.vertical, OmuIOSTema.Espaco.medio)
        .frame(maxWidth: deitado ? 520 : 380)
        .frame(maxWidth: .infinity)
    }
}

extension VazioComPapagaioIOS where Acoes == EmptyView {
    init(pose: PoseDoPapagaio, titulo: String, mensagem: String, altura: CGFloat = 112) {
        self.init(pose: pose, titulo: titulo, mensagem: mensagem, altura: altura) { EmptyView() }
    }
}

/// O papagaio com um sinal de vida: pisca de vez em quando e, falando, mexe o
/// bico ao aparecer. Com Reduzir Movimento, fica na pose.
private struct PapagaioVivoIOS: View {
    let pose: PoseDoPapagaio

    @State private var bico = 0.0
    @State private var piscada = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduzirMovimento

    var body: some View {
        PapagaioMarca(
            abertura: pose == .descansando ? 0.35 : 1,
            bico: bico,
            piscada: pose == .contente ? 1 : piscada,
            cores: .original
        )
        .rotationEffect(.degrees(pose == .procurando ? -9 : 0), anchor: .bottom)
        .task {
            guard !reduzirMovimento else { return }
            if pose == .falando { await falar() }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3.4))
                guard !Task.isCancelled else { return }
                withAnimation(.easeIn(duration: 0.08)) { piscada = 1 }
                try? await Task.sleep(for: .milliseconds(130))
                withAnimation(.easeOut(duration: 0.14)) { piscada = 0 }
            }
        }
    }

    private func falar() async {
        for abertura in [0.9, 0.2, 0.7, 0.1, 0.8, 0] {
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.15)) { bico = abertura }
            try? await Task.sleep(for: .milliseconds(170))
        }
    }
}

// MARK: - Pastas

struct PastaVaziaIOS: View {
    let pasta: String

    var body: some View {
        VazioComPapagaioIOS(
            pose: .descansando,
            titulo: "“\(pasta)” está vazia",
            mensagem: "Em Conversas, deslize uma delas para a direita e toque em Mover."
        )
    }
}

struct TudoOrganizadoIOS: View {
    var body: some View {
        VazioComPapagaioIOS(
            pose: .contente, titulo: "Tudo organizado", mensagem: "Todas as conversas estão em alguma pasta."
        )
    }
}

// MARK: - Primeiro uso

/// A primeira tela de quem nunca gravou: diz o que o app faz e aponta para a
/// bola, que é por onde se começa.
struct PrimeiroUsoIOS: View {
    let importando: Bool
    let aoImportar: () -> Void
    let aoVerExemplo: () -> Void

    @Environment(\.dynamicTypeSize) private var tamanhoDoTexto
    @Environment(\.verticalSizeClass) private var alturaDaTela

    /// A seta só ajuda quando a bola está logo abaixo dela.
    private var apontaParaABola: Bool { !tamanhoDoTexto.isAccessibilitySize && alturaDaTela != .compact }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            VazioComPapagaioIOS(
                pose: .falando,
                titulo: "Fale. Eu anoto.",
                mensagem: "Deixe o \(EsteAparelho.nome) na mesa e converse. O Ōmu grava, transcreve aqui mesmo e guarda cada palavra para você achar depois.",
                altura: 124
            ) {
                acoes
            }
            Spacer(minLength: OmuIOSTema.Espaco.medio)
            // Acima de onde o conteúdo começa a esmaecer.
            if apontaParaABola { SetaParaABolaIOS().padding(.bottom, OmuIOSTema.Espaco.amplo) }
        }
    }

    @ViewBuilder
    private var acoes: some View {
        if importando {
            HStack(spacing: OmuIOSTema.Espaco.curto) {
                ProgressView()
                Text("Importando…")
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(OmuIOSTema.textoSecundario)
            .frame(minHeight: OmuIOSTema.alvoDeToque)
            .accessibilityElement(children: .combine)
        } else {
            // Um ao lado do outro só quando os dois cabem inteiros.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: OmuIOSTema.Espaco.curto) { botoes(larguraTotal: false) }.fixedSize()
                VStack(spacing: OmuIOSTema.Espaco.curto) { botoes(larguraTotal: true) }
            }
        }
    }

    @ViewBuilder
    private func botoes(larguraTotal: Bool) -> some View {
        Button("Ver um exemplo", action: aoVerExemplo).buttonStyle(.omuSecundario(larguraTotal: larguraTotal))
        Button("Importar áudio", action: aoImportar).buttonStyle(.omuSecundario(larguraTotal: larguraTotal))
    }
}

/// "Toque para gravar", com uma seta desenhada que desce até a bola.
struct SetaParaABolaIOS: View {
    @State private var descendo = false
    @Environment(\.accessibilityReduceMotion) private var reduzirMovimento

    var body: some View {
        VStack(spacing: 6) {
            Text("Toque para gravar")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(OmuIOSTema.destaqueEscuro)
            Seta()
                .stroke(OmuIOSTema.destaqueEscuro, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                .frame(width: 26, height: 40)
        }
        .offset(y: descendo ? 5 : -3)
        .onAppear {
            guard !reduzirMovimento else { return }
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { descendo = true }
        }
        .accessibilityHidden(true)
    }

    /// Uma curva solta, de traço à mão, com a ponta para baixo.
    private struct Seta: Shape {
        func path(in rect: CGRect) -> Path {
            var caminho = Path()
            let ponta = CGPoint(x: rect.midX, y: rect.maxY)
            caminho.move(to: CGPoint(x: rect.midX - rect.width * 0.16, y: rect.minY))
            caminho.addCurve(
                to: ponta,
                control1: CGPoint(x: rect.midX + rect.width * 0.46, y: rect.minY + rect.height * 0.26),
                control2: CGPoint(x: rect.midX - rect.width * 0.30, y: rect.minY + rect.height * 0.62)
            )
            caminho.move(to: CGPoint(x: ponta.x - rect.width * 0.34, y: ponta.y - rect.height * 0.24))
            caminho.addLine(to: ponta)
            caminho.addLine(to: CGPoint(x: ponta.x + rect.width * 0.34, y: ponta.y - rect.height * 0.24))
            return caminho
        }
    }
}

// MARK: - Busca sem resultado

struct BuscaSemResultadoIOS: View {
    let termo: String
    let nomeDaEquipe: String?
    /// Conversas em que a busca só enxerga o título.
    let semTranscricao: Int
    let aoBuscar: (String) -> Void

    private var sugestoes: [String] { BuscaDaBibliotecaIOS.sugestoes(para: termo) }

    var body: some View {
        ScrollView {
            VazioComPapagaioIOS(pose: .procurando, titulo: "Nada com “\(termo)”", mensagem: mensagem, altura: 84) {
                if !sugestoes.isEmpty {
                    VStack(spacing: OmuIOSTema.Espaco.curto) {
                        ForEach(sugestoes, id: \.self) { palavra in
                            Button("Buscar só “\(palavra)”") { aoBuscar(palavra) }
                        }
                    }
                    .buttonStyle(.omuSecundario)
                }
            }
            .padding(.top, OmuIOSTema.Espaco.amplo)
        }
        .scrollDismissesKeyboard(.immediately)
        .folgaDoRodape()
        .background(OmuIOSTema.fundo.ignoresSafeArea())
    }

    private var mensagem: String {
        var partes: [String] = []
        if let nomeDaEquipe {
            partes.append("Procurei nas conversas de \(nomeDaEquipe). As suas ficam no espaço Pessoal.")
        } else {
            partes.append("Procurei em títulos, falas, notas e resumos.")
        }
        if sugestoes.isEmpty { partes.append("Tente um pedaço da palavra, ou outra que tenha sido dita.") }
        if semTranscricao == 1 {
            partes.append("Uma conversa ainda não foi transcrita e ficou de fora.")
        } else if semTranscricao > 1 {
            partes.append("\(semTranscricao) conversas ainda não foram transcritas e ficaram de fora.")
        }
        return partes.joined(separator: " ")
    }
}
