import PapagaioCore
import SwiftUI

/// Os lugares do app e, no rodapé, a barra do iPhone: a bola de gravar no meio, com ajustes e importação dos lados.
struct BarraLateral<Conta: View>: View {
    @Bindable var navegacao: NavegacaoDoMac
    let pastas: PastasDoMac
    let quantidades: Quantidades
    let bola: EstadoDaBola
    let podeGravar: Bool
    let acoes: AcoesNaLista
    let aoGravar: () -> Void
    let aoImportar: () -> Void
    @ViewBuilder let conta: Conta

    struct Quantidades: Equatable {
        var conversas = 0
        var favoritas = 0
        var tarefas = 0
        var apagadas = 0
    }

    @State private var criandoPasta = false
    @State private var renomeando: String?
    @State private var apagando: String?
    @State private var nome = ""

    var body: some View {
        List(selection: Binding { navegacao.lugar } set: { if let novo = $0 { navegacao.lugar = novo } }) {
            Section {
                linha(.conversas, "Conversas".localized, "waveform", quantidades.conversas)
                linha(.favoritas, "Favoritas".localized, "star", quantidades.favoritas)
                linha(.tarefas, "Tarefas".localized, "checklist", quantidades.tarefas)
                linha(.midias, "Mídias".localized, "photo.on.rectangle", 0)
                linha(.apagadas, "Apagadas".localized, "trash", quantidades.apagadas)
            }
            Section {
                ForEach(pastas.nomes, id: \.self) { pasta in
                    linhaDaPasta(pasta)
                }
                if pastas.nomes.isEmpty {
                    Button("Criar uma pasta".localized, systemImage: "folder.badge.plus") { abrirCriacao() }
                        .buttonStyle(.plain)
                        .foregroundStyle(OmuTema.textoSecundario)
                }
            } header: {
                HStack {
                    Text("Pastas".localized)
                    Spacer()
                    if !pastas.nomes.isEmpty {
                        Button("Criar pasta".localized, systemImage: "plus") { abrirCriacao() }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.plain)
                            .help("Criar pasta".localized)
                            .padding(.trailing, 14)
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .tint(OmuTema.destaqueEscuro)
        .safeAreaInset(edge: .top, spacing: 0) { conta.padding(.horizontal, 10).padding(.bottom, 6) }
        .safeAreaInset(edge: .bottom, spacing: 0) { rodape }
        .alert("Criar pasta".localized, isPresented: $criandoPasta) {
            TextField("Nome da pasta".localized, text: $nome)
            Button("Criar".localized) { if pastas.criar(nome) { navegacao.lugar = .pasta(nome.trimmingCharacters(in: .whitespacesAndNewlines)) } }
            Button("Cancelar".localized, role: .cancel) {}
        }
        .alert("Renomear pasta".localized, isPresented: Binding { renomeando != nil } set: { if !$0 { renomeando = nil } }) {
            TextField("Nome da pasta".localized, text: $nome)
            Button("Salvar".localized) {
                if let antigo = renomeando { renomear(antigo) }
                renomeando = nil
            }
            Button("Cancelar".localized, role: .cancel) { renomeando = nil }
        }
        .confirmationDialog(
            "Apagar a pasta “%@”?".localized(apagando ?? ""),
            isPresented: Binding { apagando != nil } set: { if !$0 { apagando = nil } }
        ) {
            Button("Apagar pasta e conversas".localized, role: .destructive) {
                if let pasta = apagando { apagar(pasta) }
                apagando = nil
            }
        } message: {
            Text("As conversas dela vão junto para Apagadas, e dá para trazer tudo de volta por 30 dias.".localized)
        }
    }

    private func linha(_ lugar: NavegacaoDoMac.Lugar, _ titulo: String, _ simbolo: String, _ quantidade: Int) -> some View {
        Label(titulo, systemImage: simbolo)
            .badge(quantidade)
            .tag(lugar)
    }

    private func linhaDaPasta(_ pasta: String) -> some View {
        Label {
            HStack(spacing: 5) {
                Text(pasta).lineLimit(1)
                if pastas.pastaFavorita(pasta) {
                    Image(systemName: "star.fill")
                        .font(.system(size: 8))
                        .foregroundStyle(OmuTema.destaque)
                        .accessibilityLabel("Favorita".localized)
                }
            }
        } icon: {
            Image(systemName: "folder.fill").foregroundStyle(pastas.cor(de: pasta))
        }
        .badge(pastas.quantidade(em: pasta))
        .tag(NavegacaoDoMac.Lugar.pasta(pasta))
        .dropDestination(for: ConversaArrastada.self) { arrastadas, _ in
            pastas.mover(arrastadas.map(\.id), para: pasta)
            return true
        }
        .contextMenu {
            Button("Renomear…".localized, systemImage: "pencil") {
                nome = pasta
                renomeando = pasta
            }
            let favorita = pastas.pastaFavorita(pasta)
            Button(
                favorita ? "Tirar das favoritas".localized : "Marcar como favorita".localized,
                systemImage: favorita ? "star.slash" : "star"
            ) { pastas.favoritarPasta(pasta, !favorita) }
            Menu("Cor".localized, systemImage: "paintpalette") {
                ForEach(AparenciaDasPastas.Cor.allCases) { cor in
                    Button(cor.titulo.localized) { pastas.pintar(pasta, de: cor == .padrao ? nil : cor.cor) }
                }
                Divider()
                Button("Sem cor".localized) { pastas.tirarCor(da: pasta) }
                Button("Outra cor…".localized) {
                    PainelDeCores.compartilhado.abrir(com: pastas.cor(de: pasta)) { pastas.pintar(pasta, de: $0) }
                }
            }
            Divider()
            Group {
                Button("Compartilhar…".localized, systemImage: "square.and.arrow.up") {
                    acoes.exportacao.compartilhar(pasta: pasta, de: acoes.loja.biblioteca)
                }
                Button("Salvar em…".localized, systemImage: "arrow.down.circle") {
                    acoes.exportacao.salvar(pasta: pasta, de: acoes.loja.biblioteca)
                }
            }
            .disabled(pastas.quantidade(em: pasta) == 0)
            Divider()
            Button("Apagar…".localized, systemImage: "trash", role: .destructive) { apagando = pasta }
        }
    }

    private func abrirCriacao() {
        nome = ""
        criandoPasta = true
    }

    private func renomear(_ antigo: String) {
        guard pastas.renomear(antigo, para: nome) else { return }
        if navegacao.lugar == .pasta(antigo) {
            navegacao.lugar = .pasta(nome.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    private func apagar(_ pasta: String) {
        if navegacao.lugar == .pasta(pasta) { navegacao.lugar = .conversas }
        pastas.apagar(pasta)
    }

    // MARK: - Rodapé

    private static var medidas: MedidasDaBarra { MedidasDaBarra(altura: 48, bump: 20, folga: 3) }

    private var rodape: some View {
        let medidas = Self.medidas
        let forma = FormaDaBarraComBump(bump: medidas.bump, larguraDoBump: medidas.larguraDoBump)
        return HStack(alignment: .bottom, spacing: 0) {
            SettingsLink { icone("gearshape", "Ajustes".localized) }
                .buttonStyle(.plain)
                .help("Ajustes (⌘,)".localized)
            BotaoDeGravar(estado: bola, diametro: medidas.bola, aoTocar: aoGravar)
                .disabled(!podeGravar)
                .help(bola.emCurso ? "Voltar para a gravação".localized : "Gravar conversa (⌘R)".localized)
                .opacity(navegacao.bolaNoLugar ? 1 : 0)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { quadro in
                    navegacao.lugarDaBola = .init(centro: CGPoint(x: quadro.midX, y: quadro.midY), diametro: medidas.bola)
                }
                .frame(height: medidas.alturaTotal)
            Button(action: aoImportar) { icone("square.and.arrow.down", "Importar".localized) }
                .buttonStyle(.plain)
                .help("Importar um áudio (⌘O)".localized)
        }
        .frame(height: medidas.alturaTotal, alignment: .bottom)
        .padding(.bottom, OmuTema.Espaco.curto)
        .background {
            GeometryReader { geo in
                forma
                    .fill(OmuTema.superficie)
                    .overlay {
                        forma.contornoSuperior(em: CGRect(origin: .zero, size: geo.size))
                            .stroke(OmuTema.borda.opacity(0.6), lineWidth: 0.5)
                    }
            }
            .ignoresSafeArea(edges: .bottom)
        }
    }

    private func icone(_ simbolo: String, _ titulo: String) -> some View {
        VStack(spacing: 2) {
            Image(systemName: simbolo).font(.system(size: 14, weight: .semibold)).frame(height: 18)
            Text(titulo).font(OmuTema.Tipo.selo)
        }
        .foregroundStyle(OmuTema.textoSecundario)
        .frame(maxWidth: .infinity)
        .frame(height: Self.medidas.altura)
        .contentShape(.rect)
    }
}
