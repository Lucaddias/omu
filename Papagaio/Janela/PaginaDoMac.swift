import SwiftUI

/// Uma página de largura inteira: título, busca e ações no alto, e o conteúdo solto no fundo.
struct PaginaDoMac<Acoes: View, Conteudo: View>: View {
    let titulo: String
    let subtitulo: String?
    /// `false`: quem rola é o conteúdo, que ocupa a altura toda.
    let rola: Bool
    let largura: CGFloat
    let busca: Binding<String>?
    @ViewBuilder let acoes: Acoes
    @ViewBuilder let conteudo: Conteudo
    @Environment(\.altoDaJanela) private var alto

    init(
        titulo: String, subtitulo: String? = nil, rola: Bool = true, largura: CGFloat = 1_280, busca: Binding<String>? = nil,
        @ViewBuilder acoes: () -> Acoes, @ViewBuilder conteudo: () -> Conteudo
    ) {
        self.titulo = titulo
        self.subtitulo = subtitulo
        self.rola = rola
        self.largura = largura
        self.busca = busca
        self.acoes = acoes()
        self.conteudo = conteudo()
    }

    var body: some View {
        Group {
            if rola {
                ScrollView { pagina.padding(.bottom, OmuTema.Espaco.amplo) }
            } else {
                pagina.frame(maxHeight: .infinity, alignment: .top).padding(.bottom, OmuTema.Espaco.medio)
            }
        }
        .background(OmuTema.fundo.ignoresSafeArea())
    }

    private var pagina: some View {
        VStack(alignment: .leading, spacing: OmuTema.Espaco.pagina) {
            HStack(alignment: .top, spacing: OmuTema.Espaco.curto) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(titulo)
                        .font(OmuTema.Tipo.titulo)
                        .foregroundStyle(OmuTema.texto)
                        .accessibilityAddTraits(.isHeader)
                    if let subtitulo {
                        Text(subtitulo).font(OmuTema.Tipo.apoio).foregroundStyle(OmuTema.textoSecundario)
                    }
                }
                .layoutPriority(1)
                Spacer(minLength: OmuTema.Espaco.largo)
                if let busca { CampoDeBusca(titulo: "Buscar".localized, texto: busca).frame(maxWidth: 200) }
                acoes.fixedSize()
            }
            conteudo
        }
        .padding(.horizontal, OmuTema.Espaco.secao)
        .padding(.top, alto)
        .frame(maxWidth: largura, alignment: .leading)
        .frame(maxWidth: .infinity)
    }
}

/// O campo de busca do app: esc limpa e devolve o teclado.
struct CampoDeBusca: View {
    let titulo: String
    @Binding var texto: String
    var aoConfirmar: () -> Void = {}
    @FocusState private var escrevendo: Bool
    /// Muda para levar o cursor até aqui.
    var pedido = 0

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(OmuTema.textoSecundario)
                .accessibilityHidden(true)
            TextField(titulo, text: $texto)
                .textFieldStyle(.plain)
                .focused($escrevendo)
                .onSubmit(aoConfirmar)
                .onExitCommand { texto = ""; escrevendo = false }
            if !texto.isEmpty {
                Button("Limpar a busca".localized, systemImage: "xmark.circle.fill") { texto = "" }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(OmuTema.textoSecundario)
            }
        }
        .font(OmuTema.Tipo.apoio)
        .padding(.horizontal, 10)
        .frame(height: OmuTema.alvoDeToque)
        .background(OmuTema.superficie, in: Capsule())
        .overlay {
            Capsule().strokeBorder(
                escrevendo ? OmuTema.destaque.opacity(0.7) : OmuTema.borda.opacity(0.5), lineWidth: escrevendo ? 1.5 : 0.5
            )
        }
        .contentShape(Capsule())
        .onTapGesture { escrevendo = true }
        .onChange(of: pedido) { escrevendo = true }
    }
}
