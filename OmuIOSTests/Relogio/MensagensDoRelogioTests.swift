import Foundation
import Testing
@testable import OmuIOS

struct MensagensDoRelogioTests {
    @Test func idaEVoltaDeCadaCaso() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        let id = UUID()
        let conversaCompleta = ConversaNoRelogio(
            titulo: "Alinhamento semanal",
            falas: [
                FalaNoRelogio(texto: "Começamos na terça.", voz: "Marina", ordemDaVoz: 0, inicio: 0),
                FalaNoRelogio(texto: "Sem voz atribuída.", voz: nil, ordemDaVoz: nil, inicio: 4.5),
            ],
            resumo: "Entrega na terça."
        )
        let conversaSemResumo = ConversaNoRelogio(titulo: "Nota rápida", falas: [], resumo: nil)

        let situacoes: [SituacaoDoRelogio] = [
            .gravando, .esperandoIPhone, .enviando, .noIPhone,
            .transcrevendo, .abrirNoIPhone, .pronta, .falhou("Sem permissão."),
        ]

        var mensagens: [MensagemDoRelogio] = [
            .consultar([]),
            .consultar([id, UUID()]),
            .atualizar(AtualizacaoDoIPhone(id: id, revisao: 1, conteudo: .apagada)),
            .atualizar(AtualizacaoDoIPhone(id: id, revisao: 2, conteudo: .importacaoFalhou("Corrompido."))),
        ]
        for (indice, situacao) in situacoes.enumerated() {
            mensagens.append(.atualizar(AtualizacaoDoIPhone(id: id, revisao: 10 + indice, conteudo: .salva(situacao, nil))))
            mensagens.append(
                .atualizar(AtualizacaoDoIPhone(id: id, revisao: 30 + indice, conteudo: .salva(situacao, conversaCompleta)))
            )
            mensagens.append(
                .atualizar(AtualizacaoDoIPhone(id: id, revisao: 50 + indice, conteudo: .salva(situacao, conversaSemResumo)))
            )
        }

        for mensagem in mensagens {
            let lida = try decoder.decode(MensagemDoRelogio.self, from: encoder.encode(mensagem))
            #expect(lida == mensagem)
        }

        let marca = MarcaDoRelogio(id: UUID(), criadaEm: Date(timeIntervalSince1970: 1_760_000_010), instante: 10.5)
        let gravacao = ApoioDoRelogio.gravacao(id: id, duracao: 42, marcas: [marca], formato: .m4a)
        let arquivo = ArquivoDoRelogio(
            gravacao: gravacao, situacao: .pronta, confirmadaNoIPhone: true,
            conversa: conversaCompleta, ultimaRevisao: 7
        )
        #expect(try decoder.decode(GravacaoDoRelogio.self, from: encoder.encode(gravacao)) == gravacao)
        #expect(try decoder.decode(ArquivoDoRelogio.self, from: encoder.encode(arquivo)) == arquivo)
    }

    @Test func dividirEJuntarEmOrdemForaDeOrdemERepetidas() throws {
        try ApoioDoRelogio.comPastaTemporaria { raiz in
            let tamanho = ParteDoRelogio.bytesPorParte * 3 + 1_234
            let original = dadosVariados(tamanho: tamanho)
            let ordens = [
                [0, 1, 2, 3],
                [2, 0, 3, 1],
                [0, 1, 1, 0, 2, 3],
            ]

            for ordem in ordens {
                let envio = UUID()
                let partes = try ParteDoRelogio.dividir(original, envio: envio)
                #expect(partes.count == 4)
                let juntador = JuntadorDePartesDoRelogio(raiz: raiz.appending(path: envio.uuidString))
                var recebido: Data?
                var concluiu = false
                for indice in ordem {
                    concluiu = try juntador.receber(partes[indice]) { url in
                        recebido = try Data(contentsOf: url)
                    }
                    if indice != ordem.last { #expect(!concluiu) }
                }
                #expect(concluiu)
                #expect(recebido == original)
                let pastaDoEnvio = juntador.raiz.appending(path: envio.uuidString)
                #expect(!FileManager.default.fileExists(atPath: pastaDoEnvio.path))
            }

            let envioVazio = UUID()
            let partesVazio = try ParteDoRelogio.dividir(Data(), envio: envioVazio)
            #expect(partesVazio.count == 1)
            let juntadorVazio = JuntadorDePartesDoRelogio(raiz: raiz.appending(path: "vazio"))
            var vazioLido: Data?
            #expect(try juntadorVazio.receber(partesVazio[0]) { vazioLido = try Data(contentsOf: $0) })
            #expect(vazioLido == Data())
        }
    }

    @Test func faltandoUmaParteNaoConclui() throws {
        try ApoioDoRelogio.comPastaTemporaria { raiz in
            let original = dadosVariados(tamanho: ParteDoRelogio.bytesPorParte * 2 + 500)
            let partes = try ParteDoRelogio.dividir(original, envio: UUID())
            let juntador = JuntadorDePartesDoRelogio(raiz: raiz)
            var chamou = false

            for parte in partes.dropLast() {
                let concluiu = try juntador.receber(parte) { _ in chamou = true }
                #expect(!concluiu)
            }
            #expect(!chamou)
        }
    }

    @Test func seQuemConsomeFalhaReenviarAUltimaParteConclui() throws {
        try ApoioDoRelogio.comPastaTemporaria { raiz in
            let original = dadosVariados(tamanho: ParteDoRelogio.bytesPorParte * 2 + 300)
            let envio = UUID()
            let partes = try ParteDoRelogio.dividir(original, envio: envio)
            let juntador = JuntadorDePartesDoRelogio(raiz: raiz)

            for parte in partes.dropLast() {
                #expect(try !juntador.receber(parte) { _ in })
            }
            #expect(throws: CocoaError(.fileWriteUnknown)) {
                try juntador.receber(partes[partes.count - 1]) { _ in
                    throw CocoaError(.fileWriteUnknown)
                }
            }

            var recuperado: Data?
            let concluiu = try juntador.receber(partes[partes.count - 1]) { url in
                recuperado = try Data(contentsOf: url)
            }
            #expect(concluiu)
            #expect(recuperado == original)
            #expect(!FileManager.default.fileExists(atPath: raiz.appending(path: envio.uuidString).path))
        }
    }

    @Test func reenviarComOutroTotalRecomecaEValemAsNovas() throws {
        try ApoioDoRelogio.comPastaTemporaria { raiz in
            let envio = UUID()
            let antigo = dadosVariados(tamanho: ParteDoRelogio.bytesPorParte * 2 + 100, semente: 1)
            let novo = dadosVariados(tamanho: ParteDoRelogio.bytesPorParte + 200, semente: 2)
            let partesAntigas = try ParteDoRelogio.dividir(antigo, envio: envio)
            let partesNovas = try ParteDoRelogio.dividir(novo, envio: envio)
            #expect(partesAntigas.count == 3)
            #expect(partesNovas.count == 2)

            let juntador = JuntadorDePartesDoRelogio(raiz: raiz)
            #expect(try !juntador.receber(partesAntigas[0]) { _ in })
            #expect(try !juntador.receber(partesNovas[0]) { _ in })

            var resultado: Data?
            #expect(try juntador.receber(partesNovas[1]) { resultado = try Data(contentsOf: $0) })
            #expect(resultado == novo)
        }
    }

    @Test func reenviarComOutroConteudoRecomecaEValemAsNovas() throws {
        try ApoioDoRelogio.comPastaTemporaria { raiz in
            let envio = UUID()
            let antigo = dadosVariados(tamanho: ParteDoRelogio.bytesPorParte * 2 + 400, semente: 10)
            let novo = dadosVariados(tamanho: ParteDoRelogio.bytesPorParte * 2 + 400, semente: 99)
            let partesA = try ParteDoRelogio.dividir(antigo, envio: envio)
            let partesB = try ParteDoRelogio.dividir(novo, envio: envio)
            #expect(partesA.count == 3)
            #expect(partesB.count == 3)

            let juntador = JuntadorDePartesDoRelogio(raiz: raiz)
            #expect(try !juntador.receber(partesA[0]) { _ in })
            #expect(try !juntador.receber(partesA[1]) { _ in })
            #expect(try !juntador.receber(partesB[0]) { _ in })
            // A parte 1 antiga deve ter sido descartada ao receber B0 com outro conteúdo.
            #expect(try !juntador.receber(partesB[2]) { _ in })

            var resultado: Data?
            #expect(try juntador.receber(partesB[1]) { resultado = try Data(contentsOf: $0) })
            #expect(resultado == novo)
        }
    }

    @Test func nenhumaParteCodificadaPassaDe65000Bytes() throws {
        let grande = dadosVariados(tamanho: 210_000, semente: 42)
        let exato = dadosVariados(tamanho: ParteDoRelogio.bytesPorParte, semente: 7)
        for carga in [grande, exato] {
            let partes = try ParteDoRelogio.dividir(carga, envio: UUID())
            for parte in partes {
                let codificada = try parte.codificar()
                #expect(codificada.count <= ParteDoRelogio.bytesPorMensagem)
            }
        }
    }

    @Test func esquecerTiraSoAsVelhas() throws {
        try ApoioDoRelogio.comPastaTemporaria { raiz in
            let juntador = JuntadorDePartesDoRelogio(raiz: raiz)
            let antigo = UUID()
            let novo = UUID()
            let dados = dadosVariados(tamanho: ParteDoRelogio.bytesPorParte + 100)
            let partesAntigo = try ParteDoRelogio.dividir(dados, envio: antigo)
            let partesNovo = try ParteDoRelogio.dividir(dados, envio: novo)

            #expect(try !juntador.receber(partesAntigo[0]) { _ in })
            #expect(try !juntador.receber(partesNovo[0]) { _ in })

            let pastaAntiga = raiz.appending(path: antigo.uuidString, directoryHint: .isDirectory)
            let dataVelha = Date.now.addingTimeInterval(-3 * 24 * 3_600)
            try FileManager.default.setAttributes([.modificationDate: dataVelha], ofItemAtPath: pastaAntiga.path)

            juntador.esquecer(antesDe: Date.now.addingTimeInterval(-24 * 3_600))

            #expect(!FileManager.default.fileExists(atPath: pastaAntiga.path))
            #expect(try !juntador.receber(partesAntigo[1]) { _ in })

            var montado: Data?
            #expect(try juntador.receber(partesNovo[1]) { montado = try Data(contentsOf: $0) })
            #expect(montado == dados)
        }
    }

    private func dadosVariados(tamanho: Int, semente: UInt8 = 3) -> Data {
        Data((0..<tamanho).map { UInt8((($0 &* 37) &+ Int(semente) &* 13) & 0xFF) })
    }
}
