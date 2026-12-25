import Foundation
import PapagaioCore
import Testing
@testable import OmuIOS

struct DadosDosAjustesTests {
    @Test func codigoNormalizaUmaColagemEExigeSeisCaracteres() {
        let codigo = CodigoDeEquipeNosAjustes.normalizar(" ab-3c d2\n")
        #expect(codigo == "AB3CD2")
        #expect(CodigoDeEquipeNosAjustes.completo(codigo))
        for incompletoOuInvalido in ["", "A", "AB3CD", "AB3CD20", "ab3cd2", "A 3CD2"] {
            #expect(!CodigoDeEquipeNosAjustes.completo(incompletoOuInvalido))
        }
    }

    @Test func medeAudiosModelosEParciaisSemContarBancoNemOutrosModelos() async throws {
        let raiz = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let armazenamento = Armazenamento(raiz: raiz)
        let conversa = try armazenamento.criarPastaDaGravacao(id: UUID())
        defer { try? FileManager.default.removeItem(at: raiz) }

        func criar(_ nome: String, na pasta: URL, bytes: Int) throws {
            try Data(repeating: 0, count: bytes).write(to: pasta.appendingPathComponent(nome))
        }

        try FileManager.default.createDirectory(at: armazenamento.pastaDeModelos, withIntermediateDirectories: true)
        try criar("microfone.wav", na: conversa, bytes: 110)
        try criar("gravacao.mp3", na: conversa, bytes: 91)
        try criar("marcador.json", na: conversa, bytes: 70)
        try criar("biblioteca.sqlite", na: raiz, bytes: 52)
        try criar(ModeloWhisper.base.peso.nomeArquivo, na: armazenamento.pastaDeModelos, bytes: 315)
        try criar(ModeloWhisper.tiny.peso.nomeArquivo + ".parcial", na: armazenamento.pastaDeModelos, bytes: 184)
        try criar("outro-modelo.bin", na: armazenamento.pastaDeModelos, bytes: 295)

        let medido = await EspacoDosAjustes.medir(raiz: raiz)
        #expect(medido == EspacoDosAjustes(audios: 201, whisper: 499))
        #expect(medido.total == 700)
        let vazio = await EspacoDosAjustes.medir(raiz: raiz.appendingPathComponent("ausente"))
        #expect(vazio.total == 0)
    }

    @Test func textosDeContaCotaELixeira() {
        #expect(ContaDosAjustes.conectada.titulo == "Conta conectada")
        #expect(ContaDosAjustes.semConta.explicacao.contains("Conta Apple"))
        #expect(ContaDosAjustes.indisponivel.explicacao.contains("tente novamente"))
        #expect(DadosDosAjustes.cota(.livre) == "Dentro do limite")
        #expect(DadosDosAjustes.cota(.init(proximaDoLimite: true)) == "Perto do limite")
        #expect(DadosDosAjustes.cota(.init(proximaDoLimite: true, limiteAtingido: true)) == "Limite atingido")
        #expect(DadosDosAjustes.erroDeDownload("O servidor respondeu 500.").contains("conversas continuam salvas"))
        let faltaEspaco = "São necessários 2 GB livres neste aparelho."
        #expect(DadosDosAjustes.erroDeDownload(faltaEspaco) == faltaEspaco)
        #expect(DadosDosAjustes.diasRestantes(30) == "Restam 30 dias")
        #expect(DadosDosAjustes.diasRestantes(1) == "Resta 1 dia")
        #expect(DadosDosAjustes.diasRestantes(0) == "Será apagada em breve")
    }

    @Test func mensagensDeCloudKitFalamComQuemUsaOIPhone() {
        let conta = ErroDeEquipeCloudKit.contaICloudIndisponivel.errorDescription
        #expect(conta?.contains("deste iPhone") == true)
        let conversa = DiagnosticoDaSincronizacaoCloudKit.mensagem(paraTexto: "did not find record type: conversa")
        #expect(conversa.contains("Você entrou na equipe"))
        #expect(!conversa.contains("Dashboard"))
    }
}
