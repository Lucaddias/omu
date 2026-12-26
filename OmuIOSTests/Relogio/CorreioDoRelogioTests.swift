import Foundation
import Testing
@testable import OmuIOS

struct CorreioDoRelogioTests {
    @Test func saiNaOrdemEmQueChegou() throws {
        try ApoioDoRelogio.comPastaTemporaria { raiz in
            let correio = CorreioDoRelogio(raiz: raiz)
            let mensagens: [MensagemDoRelogio] = [
                .consultar([UUID()]),
                .atualizar(AtualizacaoDoIPhone(id: UUID(), revisao: 1, conteudo: .salva(.noIPhone, nil))),
                .atualizar(AtualizacaoDoIPhone(id: UUID(), revisao: 2, conteudo: .salva(.transcrevendo, nil))),
                .atualizar(AtualizacaoDoIPhone(id: UUID(), revisao: 3, conteudo: .apagada)),
            ]
            for mensagem in mensagens {
                try correio.receber(mensagem)
                Thread.sleep(forTimeInterval: 0.002)
            }

            #expect(correio.retirar() == mensagens)
            #expect(correio.retirar().isEmpty)
        }
    }

    @Test func mensagemCorrompidaSaiJuntoENaoSeguraAsOutras() throws {
        try ApoioDoRelogio.comPastaTemporaria { raiz in
            let correio = CorreioDoRelogio(raiz: raiz)
            let primeira: MensagemDoRelogio = .consultar([UUID()])
            let segunda: MensagemDoRelogio = .atualizar(
                AtualizacaoDoIPhone(id: UUID(), revisao: 9, conteudo: .salva(.pronta, nil))
            )

            try correio.receber(primeira)
            Thread.sleep(forTimeInterval: 0.002)
            let micros = Int64((Date().timeIntervalSince1970 * 1_000_000).rounded())
            let corrompida = raiz.appending(path: String(format: "%016lld-corrompida.json", micros))
            let desconhecida = raiz.appending(path: String(format: "%016lld-desconhecida.json", micros + 1))
            try Data("{nao valido".utf8).write(to: corrompida, options: .atomic)
            try Data("{\"casoFuturo\":true}".utf8).write(to: desconhecida, options: .atomic)
            Thread.sleep(forTimeInterval: 0.002)
            try correio.receber(segunda)

            #expect(correio.retirar() == [primeira, segunda])
            let restantes = try FileManager.default.contentsOfDirectory(atPath: raiz.path)
            #expect(restantes.isEmpty)
        }
    }
}
