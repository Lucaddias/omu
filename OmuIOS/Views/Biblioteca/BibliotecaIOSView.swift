import PapagaioCore
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Conversas do espaço ativo (Pessoal ou uma equipe), com a busca no topo
/// e as pastas como atalhos logo abaixo dela.
struct BibliotecaIOSView: View {
    let store: OmuIOSStore
    @Bindable var navegador: NavegadorIOS

    @State private var busca = BuscaDaBibliotecaIOS()
    @State private var tentativa = 0
    @State private var pastaEscolhida: String?
    @State private var topo = TopoDaLista()
    @State private var topoDaBusca = TopoDaLista()
    @State private var importando = false
    @State private var criandoPasta = false
    @FocusState private var buscando: Bool
    @Environment(\.verticalSizeClass) private var altura

    private var equipes: EquipesIOS { store.equipes }

    /// A pasta pode ter sido renomeada ou apagada na outra aba.
    private var pastaAtiva: String? {
        pastaEscolhida.flatMap { store.pastas.nomes.contains($0) ? $0 : nil }
    }

    var body: some View {
        NavigationStack(path: $navegador.caminhoDasConversas) {
            conteudo
                .navigationTitle(equipes.espacoAtivo?.nome ?? "Conversas")
                .navigationSubtitle(store.emEquipe ? "Só leitura no \(EsteAparelho.nome)" : "")
                // Compacto de propósito: a seta do menu de espaços fica à vista
                // (com título grande ela some) e cabem mais conversas na tela.
                .toolbarTitleDisplayMode(.inline)
                .toolbarTitleMenu { menuDeEspacos }
                .toolbar { botoes }
                .searchable(
                    text: $busca.texto,
                    // Deitado, a busca sai do caminho enquanto se rola.
                    placement: .navigationBarDrawer(displayMode: altura == .compact ? .automatic : .always),
                    prompt: "Buscar em títulos, falas e notas"
                )
                .searchFocused($buscando)
                .task(id: chaveDaBusca) { await busca.buscar { try await store.buscar($0) } }
                .refreshable { await store.atualizar() }
                .navigationDestination(for: DestinoIOS.self) { DestinoIOSView(store: store, destino: $0) }
                .fileImporter(
                    isPresented: $importando, allowedContentTypes: [.audio], allowsMultipleSelection: true
                ) { resultado in
                    switch resultado {
                    case let .success(urls): Task { await store.biblioteca.importar(urls) }
                    case .failure: store.avisos.erro("Não foi possível abrir o arquivo. Tente de novo.")
                    }
                }
                .criarPasta($criandoPasta, store: store)
                .onChange(of: equipes.espacoAtivo?.id) {
                    pastaEscolhida = nil
                    // O achado de um espaço não existe no outro.
                    busca.esquecer()
                }
                .onChange(of: navegador.pedidosDeTopo) { subirOuBuscar() }
        }
        .environment(navegador)
    }

    @ViewBuilder
    private var conteudo: some View {
        if busca.ativa {
            ResultadosDaBuscaIOS(store: store, busca: busca, topo: topoDaBusca) { tentativa += 1 }
        } else if store.emEquipe {
            ConversasDaEquipeIOS(store: store, topo: topo)
        } else {
            pessoais
        }
    }

    private var pessoais: some View {
        let todas = store.biblioteca.cartoes
        let primeiroUso = todas.isEmpty && store.biblioteca.carregada
        return ListaDeConversasIOS(
            store: store,
            cartoes: pastaAtiva.map { store.pastas.conversas(em: $0, de: todas) } ?? todas,
            mostrarPasta: pastaAtiva == nil,
            topo: topo
        ) {
            if !primeiroUso {
                if !store.pastas.nomes.isEmpty {
                    Section {
                        AtalhosDePastasIOS(
                            nomes: store.pastas.nomes,
                            escolhida: Binding(get: { pastaAtiva }, set: { pastaEscolhida = $0 })
                        )
                        .linhaSolta()
                    }
                    .listSectionSpacing(OmuIOSTema.Espaco.minimo)
                }
                if store.biblioteca.importando { LinhaDeImportacaoIOS() }
            }
        } vazio: {
            if let pastaAtiva {
                PastaVaziaIOS(pasta: pastaAtiva)
            } else {
                PrimeiroUsoIOS(
                    importando: store.biblioteca.importando,
                    aoImportar: { importando = true },
                    aoVerExemplo: { Task { await store.biblioteca.importarExemplo() } }
                )
            }
        }
    }

    // MARK: - Alto da tela

    @ToolbarContentBuilder
    private var botoes: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("Ajustes", systemImage: "gearshape") { navegador.ajustes = .inicio }
        }
        if !store.emEquipe {
            ToolbarItem(placement: .topBarTrailing) {
                // Não é um "+": num gravador, ele parece o botão de gravar.
                Menu("Adicionar", systemImage: "square.and.arrow.down") {
                    Button("Importar áudio…", systemImage: "waveform.badge.plus") { importando = true }
                        .disabled(store.biblioteca.importando)
                    Button("Nova pasta…", systemImage: "folder.badge.plus") { criandoPasta = true }
                }
            }
        }
    }

    @ViewBuilder
    private var menuDeEspacos: some View {
        // `Picker`, e não botões com ✓: assim o VoiceOver diz qual está ativo.
        Picker("Espaço", selection: Binding(
            get: { equipes.espacoAtivo?.id },
            set: { id in
                let equipe = equipes.equipes.first { $0.id == id }
                Task { await equipes.ativar(equipe) }
            }
        )) {
            Label("Pessoal", systemImage: "person.crop.circle").tag(String?.none)
            ForEach(equipes.equipes) { Label($0.nome, systemImage: "person.2").tag(Optional($0.id)) }
        }
        .pickerStyle(.inline)
        Button("Entrar numa equipe…", systemImage: "person.badge.plus") { navegador.ajustes = .equipes }
    }

    /// Tocar em "Conversas" com ela já aberta: sobe; se já está no alto, põe o
    /// cursor na busca, que fica longe do polegar.
    private func subirOuBuscar() {
        guard navegador.aba == .conversas else { return }
        let atual = busca.ativa ? topoDaBusca : topo
        if atual.chegou { buscando = true } else { atual.subir() }
    }

    // MARK: - Busca

    /// Refaz também quando a biblioteca muda: uma transcrição que acabou de
    /// sair pode ter o que a pessoa procura.
    private struct ChaveDaBusca: Equatable {
        let termo: String
        let espaco: String?
        let cartoes: [CartaoDaConversa]
        let notas: Int
        let tentativa: Int
    }

    private var chaveDaBusca: ChaveDaBusca {
        ChaveDaBusca(
            termo: busca.termo, espaco: equipes.espacoAtivo?.id,
            cartoes: busca.ativa ? store.cartoesVisiveis : [],
            notas: store.biblioteca.mudancasNasNotas, tentativa: tentativa
        )
    }
}

/// Um áudio a caminho, no lugar em que a conversa vai aparecer.
struct LinhaDeImportacaoIOS: View {
    var body: some View {
        Section {
            HStack(spacing: OmuIOSTema.Espaco.medio) {
                ProgressView().tint(OmuIOSTema.destaqueEscuro)
                Text("Importando áudio…")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(OmuIOSTema.texto)
            }
            .padding(.vertical, OmuIOSTema.Espaco.minimo)
            .accessibilityElement(children: .combine)
            .linhaOmu()
        }
    }
}

/// "iPhone" ou "iPad", para os textos que falam do aparelho.
enum EsteAparelho {
    @MainActor static var nome: String { UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone" }
}

extension View {
    /// Conteúdo da lista que não é linha: sem fundo, sem traço e sem recuo.
    func linhaSolta() -> some View {
        listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}
