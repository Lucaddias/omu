import Foundation
import Testing
@testable import OmuIOS

struct CaixaDeAudioDoRelogioTests {
    @Test func audioRepetidoNaoTrocaOPrimeiro() throws {
        try ApoioDoRelogio.comPastaTemporaria { raiz in
            let caixa = CaixaDeAudioDoRelogio(raiz: raiz.appending(path: "Caixa"))
            let id = UUID()
            let primeira = ApoioDoRelogio.gravacao(id: id, criadaEm: Date(timeIntervalSince1970: 1_760_000_100), duracao: 4)
            let segunda = ApoioDoRelogio.gravacao(id: id, criadaEm: Date(timeIntervalSince1970: 1_760_000_999), duracao: 9)

            let origem1 = raiz.appending(path: "a1.wav")
            let origem2 = raiz.appending(path: "a2.wav")
            try Data("primeiro".utf8).write(to: origem1, options: .atomic)
            try Data("segundo".utf8).write(to: origem2, options: .atomic)

            try caixa.receber(origem1, gravacao: primeira)
            try caixa.receber(origem2, gravacao: segunda)

            let entradas = caixa.listar()
            #expect(entradas.count == 1)
            #expect(entradas[0].gravacao == primeira)
            #expect(try Data(contentsOf: entradas[0].audio) == Data("primeiro".utf8))
        }
    }

    @Test func pastaSoComJsonNaoAparece() throws {
        try ApoioDoRelogio.comPastaTemporaria { raiz in
            let pastaDaCaixa = raiz.appending(path: "Caixa")
            let caixa = CaixaDeAudioDoRelogio(raiz: pastaDaCaixa)

            let semAudio = ApoioDoRelogio.gravacao(duracao: 5)
            let pastaSemAudio = pastaDaCaixa.appending(path: semAudio.id.uuidString, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: pastaSemAudio, withIntermediateDirectories: true)
            try JSONEncoder().encode(semAudio)
                .write(to: pastaSemAudio.appending(path: "gravacao.json"), options: .atomic)

            let idTrocado = ApoioDoRelogio.gravacao(duracao: 5)
            let pastaTrocada = pastaDaCaixa.appending(path: UUID().uuidString, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: pastaTrocada, withIntermediateDirectories: true)
            try JSONEncoder().encode(idTrocado)
                .write(to: pastaTrocada.appending(path: "gravacao.json"), options: .atomic)
            try Data("audio".utf8).write(to: pastaTrocada.appending(path: "audio.wav"), options: .atomic)

            #expect(caixa.listar().isEmpty)
        }
    }

    @Test func duracaoEMarcasInvalidasSaoRecusadas() throws {
        try ApoioDoRelogio.comPastaTemporaria { raiz in
            let caixa = CaixaDeAudioDoRelogio(raiz: raiz.appending(path: "Caixa"))
            let duracoesInvalidas: [TimeInterval] = [0, 0.5, -2, .nan, .infinity]
            for duracao in duracoesInvalidas {
                let origem = raiz.appending(path: "d-\(UUID().uuidString).wav")
                try Data("x".utf8).write(to: origem, options: .atomic)
                #expect(throws: CocoaError(.fileReadCorruptFile)) {
                    try caixa.receber(origem, gravacao: ApoioDoRelogio.gravacao(duracao: duracao))
                }
            }

            let instantesInvalidos: [TimeInterval] = [-0.1, .nan, .infinity]
            for instante in instantesInvalidos {
                let origem = raiz.appending(path: "m-\(UUID().uuidString).wav")
                try Data("x".utf8).write(to: origem, options: .atomic)
                let marca = MarcaDoRelogio(id: UUID(), criadaEm: .now, instante: instante)
                #expect(throws: CocoaError(.fileReadCorruptFile)) {
                    try caixa.receber(origem, gravacao: ApoioDoRelogio.gravacao(duracao: 5, marcas: [marca]))
                }
            }

            #expect(caixa.listar().isEmpty)
        }
    }
}
