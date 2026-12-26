import PapagaioCore
import SwiftUI

/// O que a busca encontrou: onde foi dito, com o termo marcado, e o caminho
/// até aquele ponto do áudio.
struct ResultadosDaBuscaIOS: View {
    let store: OmuIOSStore
    @Bindable var busca: BuscaNaBiblioteca
    var topo: TopoDaLista?
    var aoTentarDeNovo: () -> Void = {}

    @State private var acoes = AcoesDeConversaIOS()
    @State private var regua = ReguaDeDatas()

    var body: some View {
        Group {
            if busca.falhou {
                ZStack {
                    OmuIOSTema.fundo.ignoresSafeArea()
                    EstadoVazio(
                        titulo: "A busca falhou",
                        mensagem: "Suas conversas continuam guardadas. Tente de novo.",
                        simbolo: "exclamationmark.magnifyingglass"
                    ) {
                        Button("Tentar de novo", action: aoTentarDeNovo).buttonStyle(.omuSecundario)
                    }
                }
            } else if busca.demorando, busca.resultado?.termo != busca.termo {
                EsqueletoDaListaIOS()
            } else if let resultado = busca.resultado {
                let pastas = pastasQueCasam(com: resultado.termo)
                if resultado.achados.isEmpty, pastas.isEmpty {
                    BuscaSemResultadoIOS(
                        termo: resultado.termo, nomeDaEquipe: store.equipes.espacoAtivo?.nome,
                        semTranscricao: store.cartoesVisiveis.count { !$0.foiTranscrita }
                    ) { busca.texto = $0 }
                } else {
                    lista(resultado, pastas: pastas)
                }
            } else {
                OmuIOSTema.fundo.ignoresSafeArea()
            }
        }
        .folhasDasAcoes(acoes, store: store)
        .onReceive(ViradaDoDia.avisos) { _ in regua = ReguaDeDatas() }
    }

    private func lista(_ resultado: BuscaNaBiblioteca.Resultado, pastas: [String]) -> some View {
        List {
            if !pastas.isEmpty {
                Section {
                    ForEach(pastas, id: \.self) { nome in
                        NavigationLink(value: DestinoIOS.pasta(nome)) {
                            LinhaDaPastaIOS(
                                nome: nome, simbolo: "folder.fill", termo: resultado.termo,
                                quantidade: store.pastas.conversas(em: nome, de: store.biblioteca.cartoes).count
                            )
                        }
                        .linhaOmu()
                    }
                } header: {
                    CabecalhoDeSecaoIOS(pastas.count == 1 ? "Pasta" : "Pastas")
                }
            }
            if !resultado.achados.isEmpty {
                Section {
                    ForEach(resultado.achados) { achado in
                        NavigationLink(
                            value: DestinoIOS.conversa(
                                achado.id, foco: FocoNaConversa(achado, termo: resultado.termo)
                            )
                        ) {
                            LinhaDoAchado(
                                achado: achado, termo: resultado.termo, regua: regua,
                                pasta: store.emEquipe ? nil : store.pastas.pasta(de: achado.id)
                            )
                        }
                        .navigationLinkIndicatorVisibility(.hidden)
                        .linhaOmu()
                        .gestosDaConversa(achado.cartao, store: store, acoes: acoes)
                    }
                } header: {
                    CabecalhoDeSecaoIOS(
                        resultado.achados.count == 1 ? "1 conversa" : "\(resultado.achados.count) conversas"
                    )
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(OmuIOSTema.Espaco.largo)
        .margensDaLista()
        .fundoOmu()
        .folgaDoRodape()
        .acompanhaOTopo(topo)
        .scrollDismissesKeyboard(.immediately)
    }

    private func pastasQueCasam(com termo: String) -> [String] {
        guard !store.emEquipe else { return [] }
        return store.pastas.nomes.filter { BuscaDeConversas.intervalo(de: termo, em: $0) != nil }
    }
}

/// Linhas-fantasma no formato das de verdade, para a troca não pular.
struct EsqueletoDaListaIOS: View {
    var linhas = 4

    var body: some View {
        List {
            Section {
                ForEach(0..<linhas, id: \.self) { _ in
                    Esqueleto(linhas: 3)
                        .padding(.vertical, OmuIOSTema.Espaco.curto)
                        .linhaOmu()
                }
            }
        }
        .listStyle(.insetGrouped)
        .margensDaLista()
        .fundoOmu()
        .scrollDisabled(true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Carregando")
    }
}
