import PapagaioCore
import SwiftUI

/// A aba Pastas: as da pessoa, o que ainda não tem pasta e o que foi apagado.
struct PastasIOSView: View {
    let store: OmuIOSStore
    @Bindable var navegador: NavegadorIOS

    @State private var criando = false
    @State private var renomeando: String?
    @State private var apagando: String?
    @State private var nomeDigitado = ""
    @State private var topo = TopoDaLista()
    @Environment(\.accessibilityReduceMotion) private var reduzirMovimento

    private var pastas: PastasIOS { store.pastas }

    var body: some View {
        NavigationStack(path: $navegador.caminhoDasPastas) {
            lista
                .navigationTitle("Pastas")
                .toolbarTitleDisplayMode(.inline)
                .navigationDestination(for: DestinoIOS.self) { DestinoIOSView(store: store, destino: $0) }
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Ajustes", systemImage: "gearshape") { navegador.ajustes = .inicio }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Nova pasta", systemImage: "folder.badge.plus") { criando = true }
                    }
                }
                .criarPasta($criando, store: store)
                .alert(
                    "Renomear pasta",
                    isPresented: Binding(get: { renomeando != nil }, set: { if !$0 { renomeando = nil } }),
                    presenting: renomeando
                ) { antigo in
                    TextField("Nome", text: $nomeDigitado)
                        .textInputAutocapitalization(.sentences)
                    Button("Cancelar", role: .cancel) {}
                    Button("Salvar") { renomear(antigo) }
                }
                .onChange(of: navegador.pedidosDeTopo) {
                    if navegador.aba == .pastas { topo.subir() }
                }
        }
        .environment(navegador)
    }

    private var lista: some View {
        // Uma passada só, e não uma por pasta.
        let quantidades = store.biblioteca.cartoes.reduce(into: [String?: Int]()) {
            $0[pastas.pasta(de: $1.id), default: 0] += 1
        }
        return List {
            if pastas.nomes.isEmpty {
                ConviteParaPastasIOS { criando = true }
            } else {
                Section {
                    ForEach(pastas.nomes, id: \.self) { linhaDaPasta($0, quantidade: quantidades[$0] ?? 0) }
                }
            }
            Section {
                NavigationLink(value: DestinoIOS.semPasta) {
                    LinhaDaPastaIOS(nome: "Sem pasta", simbolo: "tray", quantidade: quantidades[nil] ?? 0)
                }
                .linhaOmu()
                Button {
                    navegador.ajustes = .lixeira
                } label: {
                    LinhaDaPastaIOS(
                        nome: "Apagadas recentemente", simbolo: "trash",
                        quantidade: store.biblioteca.lixeira.count, abreFolha: true
                    )
                }
                .linhaOmu()
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(OmuIOSTema.Espaco.pagina)
        .margensDaLista()
        .fundoOmu()
        .folgaDoRodape()
        .acompanhaOTopo(topo)
        .animation(reduzirMovimento ? nil : OmuIOSTema.Movimento.padrao, value: pastas.nomes)
    }

    private func linhaDaPasta(_ nome: String, quantidade: Int) -> some View {
        NavigationLink(value: DestinoIOS.pasta(nome)) {
            LinhaDaPastaIOS(nome: nome, simbolo: "folder.fill", quantidade: quantidade)
        }
        .linhaOmu()
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            // Sem `role: .destructive`: ele tira a linha da tela antes de a
            // pessoa confirmar.
            Button("Apagar", systemImage: "trash") { apagando = nome }
                .tint(OmuIOSTema.deslizarApagar)
            Button("Renomear", systemImage: "pencil") { pedirNome(nome) }
                .tint(OmuIOSTema.deslizar)
        }
        .contextMenu {
            Button("Renomear…", systemImage: "pencil") { pedirNome(nome) }
            Divider()
            Button("Apagar pasta…", systemImage: "trash", role: .destructive) { apagando = nome }
        }
        // Na linha, e não na lista: vira balão, e a seta aponta para quem o
        // chamou.
        .confirmationDialog(
            "Apagar a pasta “\(nome)”?",
            isPresented: Binding(get: { apagando == nome }, set: { if !$0 { apagando = nil } }),
            titleVisibility: .visible
        ) {
            Button("Apagar pasta", role: .destructive) { apagar(nome) }
        } message: {
            Text(quantidade == 0 ? "Ela está vazia." : "As conversas não são apagadas: voltam para “Sem pasta”.")
        }
    }

    private func pedirNome(_ nome: String) {
        nomeDigitado = nome
        renomeando = nome
    }

    private func renomear(_ antigo: String) {
        let novo = nomeDigitado.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !novo.isEmpty else { return }
        guard pastas.renomear(antigo, para: novo) else {
            store.avisos.erro("Já existe uma pasta chamada “\(pastas.nomeIgual(a: novo) ?? novo)”.")
            return
        }
        if novo != antigo { sairDaPasta(antigo) }
    }

    private func apagar(_ nome: String) {
        pastas.apagar(nome)
        sairDaPasta(nome)
    }

    /// Ela pode estar aberta na outra aba, a partir da busca.
    private func sairDaPasta(_ nome: String) {
        if navegador.caminhoDasConversas.first == .pasta(nome) { navegador.caminhoDasConversas = [] }
    }
}

/// Símbolo, nome e quantas conversas.
struct LinhaDaPastaIOS: View {
    let nome: String
    let simbolo: String
    var termo = ""
    let quantidade: Int
    /// Abre uma folha em vez de empilhar: a seta não vem do link.
    var abreFolha = false

    @Environment(\.dynamicTypeSize) private var tamanhoDoTexto

    var body: some View {
        HStack(spacing: OmuIOSTema.Espaco.medio) {
            Image(systemName: simbolo)
                .font(.body)
                .foregroundStyle(OmuIOSTema.destaqueEscuro)
                .frame(minWidth: 26)
            Text(nome, destacando: termo)
                .foregroundStyle(OmuIOSTema.texto)
                .frame(maxWidth: .infinity, alignment: .leading)
            // Zero não é informação: a linha já diz que existe.
            if quantidade > 0 {
                Text(quantidade, format: .number)
                    .font(.system(.body, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(OmuIOSTema.textoSecundario)
                    .contentTransition(.numericText(value: Double(quantidade)))
            }
            if abreFolha {
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, OmuIOSTema.Espaco.minimo)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(nome)
        .accessibilityValue(quantidade == 1 ? "1 conversa" : "\(quantidade) conversas")
    }
}

/// Sem pasta nenhuma ainda: para que servem e como criar a primeira.
struct ConviteParaPastasIOS: View {
    let aoCriar: () -> Void

    var body: some View {
        Section {
            VazioComPapagaioIOS(
                pose: .descansando,
                titulo: "Cada assunto no seu lugar",
                mensagem: "Separe as conversas por cliente, projeto ou matéria. As pastas viram atalhos em Conversas."
            ) {
                Button("Nova pasta", action: aoCriar).buttonStyle(.omuPrincipal)
            }
            .padding(.vertical, OmuIOSTema.Espaco.secao)
            .linhaSolta()
        }
    }
}
