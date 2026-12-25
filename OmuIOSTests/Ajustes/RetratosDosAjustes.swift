import SwiftUI
import Testing
@testable import OmuIOS

@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["OMU_RETRATOS"] != nil))
struct RetratosDosAjustes {
    private func fotos(
        _ nome: String,
        @ViewBuilder tela: () -> some View
    ) async throws {
        try await Retrato.tirar("ajustes-\(nome)", em: .iPhonePequeno, de: tela)
        try await Retrato.tirar("ajustes-\(nome)-escuro", em: .iPhonePequeno, escuro: true, de: tela)
        try await Retrato.tirar("ajustes-\(nome)-ax3", em: .iPhonePequeno, texto: .accessibility3, de: tela)
        try await Retrato.tirar("ajustes-\(nome)-escuro-ax3", em: .iPhonePequeno, escuro: true, texto: .accessibility3, de: tela)
    }

    private func pagina<Conteudo: View>(_ titulo: String, @ViewBuilder tela: () -> Conteudo) -> some View {
        NavigationStack {
            tela()
                .navigationTitle(titulo)
                .toolbarTitleDisplayMode(.inline)
        }
        .tint(OmuIOSTema.destaqueEscuro)
    }

    @Test func entradaDiretaEConversaApagada() async throws {
        let loja = await LojaDeTeste.aberta()
        try await fotos("inicio") { ConfiguracoesIOSView(store: loja) }
        try await fotos("transcricao-iphone") { ConfiguracoesIOSView(store: loja, secao: .transcricao) }
        try await fotos("equipes-vazias") { ConfiguracoesIOSView(store: loja, secao: .equipes) }
        try await fotos("lixeira-vazia") { ConfiguracoesIOSView(store: loja, secao: .lixeira) }
        for cartao in loja.biblioteca.cartoes.prefix(2) { await loja.biblioteca.apagar(cartao.id) }
        loja.avisos.dispensar()
        try await fotos("lixeira-com-conversas") { ConfiguracoesIOSView(store: loja, secao: .lixeira) }
    }

    @Test func whisper() async throws {
        let loja = await LojaDeTeste.aberta(semente: .vazia)
        loja.modelos.motor = .whisper
        try await fotos("whisper-sem-download") { ConfiguracoesIOSView(store: loja, secao: .transcricao) }
        try await fotos("whisper-baixando") {
            pagina("Quem transcreve") {
                TranscricaoNosAjustes(store: loja, retrato: .init(progresso: 0.42, recebidos: 240_000_000))
            }
        }
        try await fotos("whisper-instalado") {
            pagina("Quem transcreve") {
                TranscricaoNosAjustes(store: loja, retrato: .init(instalado: true))
            }
        }
        try await fotos("whisper-falhou") {
            pagina("Whisper") {
                TranscricaoNosAjustes(store: loja, gerenciarWhisper: true,
                                     retrato: .init(erro: "O download do Whisper foi interrompido."))
            }
        }
        await loja.gravador.iniciar()
        try await fotos("transcricao-bloqueada") { ConfiguracoesIOSView(store: loja, secao: .transcricao) }
        await loja.gravador.descartar()
    }

    @Test func dados() async throws {
        let loja = await LojaDeTeste.aberta()
        try await fotos("resumo-indisponivel") {
            pagina("Resumo") { ResumoNosAjustes(store: loja, disponibilidadeSimulada: .sistemaNaoPronto) }
        }
        try await fotos("resumo-limite") {
            pagina("Resumo") {
                ResumoNosAjustes(
                    store: loja, disponibilidadeSimulada: .disponivel,
                    cotaSimulada: .init(limiteAtingido: true, reiniciaEm: .now.addingTimeInterval(3600))
                )
            }
        }
        try await fotos("resumo-perto-do-limite") {
            pagina("Resumo") {
                ResumoNosAjustes(store: loja, disponibilidadeSimulada: .disponivel,
                                 cotaSimulada: .init(proximaDoLimite: true))
            }
        }
        for (nome, conta) in [
            ("conectada", ContaDosAjustes.conectada), ("sem-conta", .semConta), ("erro", .indisponivel),
            ("restrita", .restrita), ("desligada", .desligada), ("verificando", .consultando)
        ] {
            try await fotos("icloud-\(nome)") {
                pagina("iCloud") { ICloudNosAjustes(conta: conta, consultar: {}) }
            }
        }
        try await fotos("armazenamento") {
            pagina("Armazenamento") {
                ArmazenamentoNosAjustes(espaco: .init(audios: 35_000_000, whisper: 574_000_000)) {
                    LinhaDeAjustes("Whisper", simbolo: "waveform", valor: "Gerenciar downloads", temSeta: true)
                    LinhaDeAjustes("Apagadas recentemente", simbolo: "trash", valor: "Revisar conversas", temSeta: true)
                }
            }
        }
        try await fotos("privacidade") { pagina("Privacidade") { PrivacidadeNosAjustes() } }
        try await fotos("sobre") { pagina("Sobre") { SobreNosAjustes(store: loja) } }
        try await fotos("convite") { ConviteDeEquipeNosAjustes(entrar: { _ in nil }, avisos: loja.avisos) }
        try await fotos("convite-enviando") {
            ConviteDeEquipeNosAjustes(entrar: { _ in nil }, avisos: loja.avisos,
                                    codigoInicial: "AB3CD2", verificando: true)
        }
        try await fotos("convite-erro") {
            ConviteDeEquipeNosAjustes(entrar: { _ in nil }, avisos: loja.avisos,
                                    codigoInicial: "AB3CD2", erroInicial: "Não encontramos uma equipe com esse código.")
        }
    }

    @Test func equipeAtivaSemCloudKit() async throws {
        let equipe = EquipeDisponivel(id: "retrato-equipe", nome: "Equipe Estúdio", papel: "Membro", quantidadeDeMembros: 3)
        let loja = await LojaDeTeste.aberta { ambiente in
            EquipesDoUsuario.salvar([equipe], em: ambiente.defaults)
        }
        await loja.equipes.ativar(equipe)
        try await fotos("equipe-ativa") { ConfiguracoesIOSView(store: loja, secao: .equipes) }
        loja.equipes.erro = "Não foi possível carregar as conversas. Confira a conexão e tente de novo."
        try await fotos("equipe-erro") { ConfiguracoesIOSView(store: loja, secao: .equipes) }
    }
}
