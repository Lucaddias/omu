import PapagaioCore
import SwiftUI
import Testing
@testable import OmuIOS

@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["OMU_RETRATOS"] != nil))
struct RetratosDaGravacao {
    @Test func estadosETamanhos() async throws {
        let loja = await LojaDeTeste.aberta(semente: .vazia)
        let sessao = SessaoParaRetrato(armazenamento: loja.armazenamento)
        let gravador = GravadorIOS(defaults: loja.ambiente.defaults) { sessao }
        let navegador = NavegadorIOS()

        func tela() -> some View {
            GravacaoIOSView(store: loja, aoFechar: {})
                .environment(navegador)
                .environment(\.gravadorParaRetrato, gravador)
                .environment(\.scenePhase, .active)
                .comAvisos(loja.avisos)
        }

        func fotografar(_ nome: String) async throws {
            let formatos: [(String, Retrato.Aparelho, DynamicTypeSize)] = [
                ("iphone", .iPhone, .large),
                ("se", .iPhonePequeno, .large),
                ("deitado", .iPhoneDeitado, .large),
                ("ax3", .iPhonePequeno, .accessibility3),
                ("ax3-deitado", .iPhoneDeitado, .accessibility3)
            ]
            for (sufixo, aparelho, texto) in formatos {
                for escuro in [false, true] {
                    try await Retrato.tirar("\(nome)-\(sufixo)-\(escuro ? "escuro" : "claro")",
                                            em: aparelho, escuro: escuro, texto: texto,
                                            espera: .milliseconds(220)) { tela() }
                }
            }
        }

        try await fotografar("parado")
        let falhas: [(String, any Error)] = [
            ("sem-permissao", ErroCaptura.semPermissaoMicrofone),
            ("sem-espaco", ErroCaptura.semEspaco),
            ("outra-falha", URLError(.cannotOpenFile))
        ]
        for (nome, erro) in falhas {
            sessao.simulada.erroAoIniciar = erro
            #expect(await gravador.iniciar() == false)
            try await fotografar(nome)
        }

        sessao.simulada.erroAoIniciar = nil
        sessao.aguardarInicio = true
        sessao.simulada.calada = true
        let iniciar = Task { await gravador.iniciar() }
        try #require(await LojaDeTeste.esperar { sessao.liberarInicio != nil })
        try await fotografar("iniciando")
        sessao.liberarInicio?.resume()
        try #require(await iniciar.value)

        for numero in 1...6 {
            gravador.anotar("Nota \(numero): alinhar os detalhes da entrega", em: gravador.tempoExato)
        }
        sessao.simulada.aoTranscreverAoVivo?(
            "Então ficou combinado: a entrega é na sexta, até as seis da tarde. Eu mando a versão final na quinta, para dar tempo de revisar. E a reunião com o cliente passa para segunda, às dez."
        )
        try #require(await LojaDeTeste.esperar { gravador.semSom })
        try await fotografar("sem-som")

        sessao.simulada.calada = false
        try #require(await LojaDeTeste.esperar { !gravador.semSom })
        sessao.simulada.aoTranscreverAoVivo?(
            "Então ficou combinado: a entrega é na sexta, até as seis da tarde. Eu mando a versão final na quinta, para dar tempo de revisar. E a reunião com o cliente passa para segunda, às dez."
        )
        try await fotografar("gravando-com-seis-notas")

        await gravador.pausar()
        try await fotografar("pausado")

        let interrupcoes: [(String, CapturaIOS.Interrupcao)] = [
            ("ligacao", .ligacaoOuOutroApp),
            ("microfone-indisponivel", .microfoneIndisponivel),
            ("audio-reiniciado", .servicoDeAudioReiniciado),
            ("espaco-acabou", .semEspaco)
        ]
        for (nome, motivo) in interrupcoes {
            await gravador.retomar()
            sessao.simulada.simularInterrupcao(motivo)
            try await fotografar(nome)
        }

        sessao.aguardarFim = true
        let concluir = Task { await gravador.concluir() }
        try #require(await LojaDeTeste.esperar { sessao.liberarFim != nil })
        try await fotografar("encerrando")
        sessao.liberarFim?.resume()
        let resultado = await concluir.value
        // As seis da pessoa e uma marca para cada interrupção.
        #expect(resultado?.notas.count == 6 + interrupcoes.count)
    }
}

/// Segura a abertura e o fechamento pelo tempo do retrato.
@MainActor
private final class SessaoParaRetrato: SessaoDeGravacaoIOS {
    let simulada: SessaoSimuladaIOS
    var aguardarInicio = false
    var aguardarFim = false
    var liberarInicio: CheckedContinuation<Void, Never>?
    var liberarFim: CheckedContinuation<Void, Never>?

    init(armazenamento: Armazenamento) {
        simulada = SessaoSimuladaIOS(armazenamento: armazenamento)
    }

    var id: UUID { simulada.id }
    var tempoDecorrido: TimeInterval { simulada.tempoDecorrido }
    var nivelNormalizado: Float { simulada.nivelNormalizado }
    var gravandoAgora: Bool { simulada.gravandoAgora }
    var aoTranscreverAoVivo: (@MainActor @Sendable (String) -> Void)? {
        get { simulada.aoTranscreverAoVivo }
        set { simulada.aoTranscreverAoVivo = newValue }
    }
    var aoInterromper: (@MainActor @Sendable (CapturaIOS.Interrupcao) -> Void)? {
        get { simulada.aoInterromper }
        set { simulada.aoInterromper = newValue }
    }
    var aoRetomarSozinha: (@MainActor @Sendable () -> Void)? {
        get { simulada.aoRetomarSozinha }
        set { simulada.aoRetomarSozinha = newValue }
    }

    func iniciar() async throws {
        if aguardarInicio { await withCheckedContinuation { liberarInicio = $0 } }
        try await simulada.iniciar()
    }

    func desistir() { simulada.desistir() }
    func pausar() async { await simulada.pausar() }
    func continuar() async { await simulada.continuar() }
    func retomarDepoisDaInterrupcao() async -> Bool { await simulada.retomarDepoisDaInterrupcao() }
    func descartar() async { await simulada.descartar() }

    func parar() async -> SessaoGravacao.Resultado {
        if aguardarFim { await withCheckedContinuation { liberarFim = $0 } }
        return await simulada.parar()
    }
}
