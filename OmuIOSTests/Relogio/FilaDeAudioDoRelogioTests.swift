import Foundation
import Testing
@testable import OmuIOS

@MainActor
struct FilaDeAudioDoRelogioTests {
    private func guardarComAudio(
        em arquivos: ArquivosDoRelogio,
        criadaEm: Date = .now,
        situacao: SituacaoDoRelogio = .esperandoIPhone,
        confirmada: Bool = false,
        comAudio: Bool = true
    ) throws -> ArquivoDoRelogio {
        let arquivo = ArquivoDoRelogio(
            gravacao: ApoioDoRelogio.gravacao(criadaEm: criadaEm, duracao: 5),
            situacao: situacao,
            confirmadaNoIPhone: confirmada
        )
        try arquivos.guardar(arquivo)
        if comAudio {
            try Data("audio".utf8).write(to: arquivos.audio(arquivo.gravacao), options: .atomic)
        }
        return arquivo
    }

    @Test func audioSoSomeDepoisDeSalva() throws {
        try ApoioDoRelogio.comPastaTemporaria { raiz in
            let arquivos = ArquivosDoRelogio(raiz: raiz)
            let fila = FilaDeAudioDoRelogio(arquivos: arquivos)
            let arquivo = try guardarComAudio(em: arquivos)
            let caminhoAudio = arquivos.audio(arquivo.gravacao).path

            try fila.receber(AtualizacaoDoIPhone(id: arquivo.id, revisao: 1, conteudo: .importacaoFalhou("Falhou")))
            #expect(FileManager.default.fileExists(atPath: caminhoAudio))

            try fila.receber(AtualizacaoDoIPhone(id: arquivo.id, revisao: 2, conteudo: .salva(.noIPhone, nil)))
            let salva = try #require(arquivos.ler(arquivo.id))
            #expect(salva.confirmadaNoIPhone)
            #expect(salva.situacao == .noIPhone)
            #expect(!FileManager.default.fileExists(atPath: caminhoAudio))

            let conversa = ConversaNoRelogio(
                titulo: "Reunião",
                falas: [FalaNoRelogio(texto: "Oi.", voz: "Falante 1", ordemDaVoz: 0, inicio: 0)],
                resumo: nil
            )
            try fila.receber(AtualizacaoDoIPhone(id: arquivo.id, revisao: 3, conteudo: .salva(.pronta, conversa)))
            #expect(arquivos.ler(arquivo.id)?.conversa == conversa)

            try fila.receber(AtualizacaoDoIPhone(id: arquivo.id, revisao: 4, conteudo: .salva(.pronta, nil)))
            #expect(arquivos.ler(arquivo.id)?.conversa == conversa)
        }
    }

    @Test func respostaComRevisaoAntigaOuIgualEIgnorada() throws {
        try ApoioDoRelogio.comPastaTemporaria { raiz in
            let arquivos = ArquivosDoRelogio(raiz: raiz)
            let fila = FilaDeAudioDoRelogio(arquivos: arquivos)
            let arquivo = try guardarComAudio(em: arquivos)

            try fila.receber(AtualizacaoDoIPhone(id: arquivo.id, revisao: 5, conteudo: .salva(.transcrevendo, nil)))
            try fila.receber(AtualizacaoDoIPhone(id: arquivo.id, revisao: 5, conteudo: .salva(.noIPhone, nil)))
            try fila.receber(AtualizacaoDoIPhone(id: arquivo.id, revisao: 3, conteudo: .apagada))

            let atual = try #require(arquivos.ler(arquivo.id))
            #expect(atual.situacao == .transcrevendo)
            #expect(atual.ultimaRevisao == 5)
        }
    }

    @Test func apagadaTiraDoRelogio() throws {
        try ApoioDoRelogio.comPastaTemporaria { raiz in
            let arquivos = ArquivosDoRelogio(raiz: raiz)
            let fila = FilaDeAudioDoRelogio(arquivos: arquivos)
            let arquivo = try guardarComAudio(em: arquivos)

            try fila.receber(AtualizacaoDoIPhone(id: arquivo.id, revisao: 1, conteudo: .apagada))

            #expect(arquivos.ler(arquivo.id) == nil)
            #expect(!FileManager.default.fileExists(atPath: arquivos.pasta(arquivo.id).path))
        }
    }

    @Test func importacaoFalhouNaoDesfazConfirmadaENuncaApagaAudio() throws {
        try ApoioDoRelogio.comPastaTemporaria { raiz in
            let arquivos = ArquivosDoRelogio(raiz: raiz)
            let fila = FilaDeAudioDoRelogio(arquivos: arquivos)

            let naoConfirmada = try guardarComAudio(em: arquivos)
            try fila.receber(
                AtualizacaoDoIPhone(id: naoConfirmada.id, revisao: 1, conteudo: .importacaoFalhou("Áudio inválido"))
            )
            let aposFalha = try #require(arquivos.ler(naoConfirmada.id))
            #expect(!aposFalha.confirmadaNoIPhone)
            #expect(aposFalha.situacao == .falhou("Áudio inválido"))
            #expect(FileManager.default.fileExists(atPath: arquivos.audio(naoConfirmada.gravacao).path))

            let confirmada = try guardarComAudio(em: arquivos)
            try fila.receber(AtualizacaoDoIPhone(id: confirmada.id, revisao: 1, conteudo: .salva(.noIPhone, nil)))
            try fila.receber(
                AtualizacaoDoIPhone(id: confirmada.id, revisao: 2, conteudo: .importacaoFalhou("Erro tardio"))
            )
            let aposErroTardio = try #require(arquivos.ler(confirmada.id))
            #expect(aposErroTardio.confirmadaNoIPhone)
            #expect(aposErroTardio.situacao == .noIPhone)
        }
    }

    @Test func limparRecentesNuncaTiraQuemNaoChegouAoIPhone() throws {
        try ApoioDoRelogio.comPastaTemporaria { raiz in
            let arquivos = ArquivosDoRelogio(raiz: raiz)
            let fila = FilaDeAudioDoRelogio(arquivos: arquivos)
            let base = Date(timeIntervalSince1970: 1_760_000_000)

            var naoConfirmadas: [ArquivoDoRelogio] = []
            var confirmadasAntigas: [ArquivoDoRelogio] = []
            var confirmadasRecentes: [ArquivoDoRelogio] = []

            for indice in 0..<25 {
                let item = try guardarComAudio(em: arquivos, criadaEm: base.addingTimeInterval(Double(indice)))
                naoConfirmadas.append(item)
            }
            for indice in 0..<3 {
                let item = try guardarComAudio(
                    em: arquivos, criadaEm: base.addingTimeInterval(Double(-100 + indice)),
                    situacao: .pronta, confirmada: true
                )
                confirmadasAntigas.append(item)
            }
            for indice in 0..<2 {
                let item = try guardarComAudio(
                    em: arquivos, criadaEm: base.addingTimeInterval(Double(100 + indice)),
                    situacao: .pronta, confirmada: true
                )
                confirmadasRecentes.append(item)
            }

            fila.limparRecentes(limite: 20)

            for item in naoConfirmadas {
                #expect(arquivos.ler(item.id) != nil)
                #expect(FileManager.default.fileExists(atPath: arquivos.audio(item.gravacao).path))
            }
            for item in confirmadasAntigas {
                #expect(arquivos.ler(item.id) == nil)
            }
            for item in confirmadasRecentes {
                #expect(arquivos.ler(item.id) != nil)
                #expect(!FileManager.default.fileExists(atPath: arquivos.audio(item.gravacao).path))
            }
        }
    }

    @Test func pendentesDeixaDeForaGravandoFalhouConfirmadaNaFilaDoSistemaESemAudio() throws {
        try ApoioDoRelogio.comPastaTemporaria { raiz in
            let arquivos = ArquivosDoRelogio(raiz: raiz)
            let fila = FilaDeAudioDoRelogio(arquivos: arquivos)

            let esperando = try guardarComAudio(em: arquivos, situacao: .esperandoIPhone)
            let enviando = try guardarComAudio(em: arquivos, situacao: .enviando)
            _ = try guardarComAudio(em: arquivos, situacao: .gravando)
            _ = try guardarComAudio(em: arquivos, situacao: .falhou("Erro"))
            _ = try guardarComAudio(em: arquivos, situacao: .noIPhone, confirmada: true)
            let naFila = try guardarComAudio(em: arquivos, situacao: .enviando)
            _ = try guardarComAudio(em: arquivos, situacao: .esperandoIPhone, comAudio: false)

            let pendentes = Set(fila.pendentes(semDuplicar: [naFila.id]).map(\.id))
            #expect(pendentes == [esperando.id, enviando.id])
        }
    }

    @Test func situacaoExibidaTrocaEnviandoPorEsperandoQuandoIPhoneLonge() {
        #expect(SituacaoDoRelogio.enviando.exibida(iPhonePorPerto: false) == .esperandoIPhone)
        #expect(SituacaoDoRelogio.enviando.exibida(iPhonePorPerto: true) == .enviando)

        let outras: [SituacaoDoRelogio] = [
            .gravando, .esperandoIPhone, .noIPhone, .transcrevendo, .abrirNoIPhone, .pronta, .falhou("Erro"),
        ]
        for situacao in outras {
            #expect(situacao.exibida(iPhonePorPerto: false) == situacao)
            #expect(situacao.exibida(iPhonePorPerto: true) == situacao)
        }
    }
}
