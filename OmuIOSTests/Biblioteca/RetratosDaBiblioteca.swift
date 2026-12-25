import PapagaioCore
import SwiftUI
import Testing
@testable import OmuIOS

/// Todos os estados da lista, da busca e das pastas. Só rodam quando há onde
/// guardar as imagens (`OMU_RETRATOS`).
@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["OMU_RETRATOS"] != nil))
struct RetratosDaBiblioteca {
    private func raiz(_ loja: OmuIOSStore, _ navegador: NavegadorIOS = NavegadorIOS()) -> some View {
        OmuIOSRootView(store: loja, navegador: navegador).environment(navegador)
    }

    private func loja(_ semente: AmbienteOmuIOS.Semente = .padrao) async -> OmuIOSStore {
        let loja = await LojaDeTeste.aberta(semente: semente)
        _ = await LojaDeTeste.esperar { !loja.processador.ocupado }
        return loja
    }

    @Test func lista() async throws {
        let loja = await loja()
        try await Retrato.tirar("lista") { raiz(loja) }
        try await Retrato.tirar("lista-escuro", escuro: true) { raiz(loja) }
        try await Retrato.tirar("lista-pequeno", em: .iPhonePequeno) { raiz(loja) }
        try await Retrato.tirar("lista-ax3", texto: .accessibility3) { raiz(loja) }
        try await Retrato.tirar("lista-deitado", em: .iPhoneDeitado) { raiz(loja) }
        try await Retrato.tirar("lista-ipad", em: .iPad) { raiz(loja) }
    }

    @Test func situacoes() async throws {
        let loja = await loja()
        let cartao = try #require(loja.biblioteca.cartoes.first)
        let situacoes: [SituacaoDaConversa] = [
            .trabalhando(.transcrevendo), .trabalhando(.naFila), .esperando, .falhou(.resumo("")), .falhou(.outra("")),
            .falhou(.semPermissaoDeFala), .falhou(.idiomaIndisponivel), .falhou(.faltaModelo), .falhou(.audioAusente),
        ]
        func tela() -> some View {
            NavigationStack {
                List {
                    ForEach(Array(situacoes.enumerated()), id: \.offset) { _, situacao in
                        LinhaDaConversaIOS(
                            cartao: cartao, situacao: situacao, regua: ReguaDeDatas(), grupo: .hoje, pasta: "Clientes"
                        )
                        .linhaOmu()
                    }
                }
                .margensDaLista()
                .fundoOmu()
            }
        }
        try await Retrato.tirar("situacoes") { tela() }
        try await Retrato.tirar("situacoes-escuro", escuro: true) { tela() }
        try await Retrato.tirar("situacoes-pequeno", em: .iPhonePequeno) { tela() }
        try await Retrato.tirar("situacoes-ax3", texto: .accessibility3) { tela() }
    }

    private func resultados(_ termo: String, em loja: OmuIOSStore) async -> some View {
        let busca = BuscaDaBibliotecaIOS(pausa: .zero)
        busca.texto = termo
        await busca.buscar { try await loja.buscar($0) }
        return NavigationStack {
            ResultadosDaBuscaIOS(store: loja, busca: busca)
                .navigationTitle("Conversas")
                .toolbarTitleDisplayMode(.inline)
                .searchable(
                    text: .constant(termo), placement: .navigationBarDrawer(displayMode: .always), prompt: "Buscar"
                )
        }
        .tint(OmuIOSTema.destaqueEscuro)
    }

    @Test func busca() async throws {
        let loja = await loja()
        let varios = await resultados("prazo", em: loja)
        try await Retrato.tirar("busca") { varios }
        try await Retrato.tirar("busca-escuro", escuro: true) { varios }
        try await Retrato.tirar("busca-ax3", texto: .accessibility3) { varios }
        let muitos = await resultados("que", em: loja)
        try await Retrato.tirar("busca-muitos") { muitos }
        let pasta = await resultados("time", em: loja)
        try await Retrato.tirar("busca-com-pasta") { pasta }
        let nada = await resultados("orçamento da reforma", em: loja)
        try await Retrato.tirar("busca-vazia") { nada }
        try await Retrato.tirar("busca-vazia-pequeno", em: .iPhonePequeno) { nada }
        let palavra = await resultados("abacaxi", em: loja)
        try await Retrato.tirar("busca-vazia-palavra", escuro: true) { palavra }
        try await Retrato.tirar("busca-esperando") {
            NavigationStack { EsqueletoDaListaIOS().navigationTitle("Conversas").toolbarTitleDisplayMode(.inline) }
        }
    }

    @Test func vazios() async throws {
        let vazia = await loja(.vazia)
        try await Retrato.tirar("vazio-primeiro-uso") { raiz(vazia) }
        try await Retrato.tirar("vazio-primeiro-uso-escuro", escuro: true) { raiz(vazia) }
        try await Retrato.tirar("vazio-primeiro-uso-pequeno", em: .iPhonePequeno) { raiz(vazia) }
        try await Retrato.tirar("vazio-primeiro-uso-ax3", texto: .accessibility3) { raiz(vazia) }
        try await Retrato.tirar("vazio-primeiro-uso-deitado", em: .iPhoneDeitado) { raiz(vazia) }
        try await Retrato.tirar("vazio-primeiro-uso-ipad", em: .iPad) { raiz(vazia) }

        let navegador = NavegadorIOS()
        navegador.aba = .pastas
        try await Retrato.tirar("pastas-nenhuma") { raiz(vazia, navegador) }

        let loja = await loja()
        loja.pastas.criar("Viagem")
        let naPasta = NavegadorIOS()
        naPasta.aba = .pastas
        naPasta.caminhoDasPastas = [.pasta("Viagem")]
        try await Retrato.tirar("vazio-pasta") { raiz(loja, naPasta) }
        for cartao in loja.biblioteca.cartoes { loja.pastas.mover(cartao.id, para: "Viagem") }
        let semPasta = NavegadorIOS()
        semPasta.aba = .pastas
        semPasta.caminhoDasPastas = [.semPasta]
        try await Retrato.tirar("vazio-tudo-organizado") { raiz(loja, semPasta) }
    }

    @Test func pastas() async throws {
        let loja = await loja()
        let ultima = try #require(loja.biblioteca.cartoes.last)
        await loja.biblioteca.apagar(ultima.id)
        loja.avisos.dispensar()
        let navegador = NavegadorIOS()
        navegador.aba = .pastas
        try await Retrato.tirar("pastas") { raiz(loja, navegador) }
        try await Retrato.tirar("pastas-escuro", escuro: true) { raiz(loja, navegador) }
        try await Retrato.tirar("pastas-ax3", texto: .accessibility3) { raiz(loja, navegador) }
        try await Retrato.tirar("pastas-deitado", em: .iPhoneDeitado) { raiz(loja, navegador) }

        let primeira = try #require(loja.biblioteca.cartoes.first)
        try await Retrato.tirar("mover") { SeletorDePastaIOS(store: loja, arquivoID: primeira.id) }
        try await Retrato.tirar("mover-escuro", escuro: true) { SeletorDePastaIOS(store: loja, arquivoID: primeira.id) }
        try await Retrato.tirar("mover-ax3", texto: .accessibility3) {
            SeletorDePastaIOS(store: loja, arquivoID: primeira.id)
        }
    }

    @Test func equipe() async throws {
        let equipe = EquipeDisponivel(id: "e1", nome: "Time Canário", papel: "Membro", quantidadeDeMembros: 5)
        let loja = await LojaDeTeste.aberta { EquipesDoUsuario.salvar([equipe], em: $0.defaults) }
        await loja.equipes.ativar(equipe)
        try await Retrato.tirar("equipe-vazia") { raiz(loja) }
        loja.equipes.erro = "Sem internet. Confira a conexão e tente de novo."
        try await Retrato.tirar("equipe-erro") { raiz(loja) }
        try await Retrato.tirar("equipe-erro-ax3", texto: .accessibility3) { raiz(loja) }
    }
}
