import AVFoundation
import Foundation
import Testing
@testable import PapagaioCore

// MARK: - Regra

private typealias Fato = RegraDaInterrupcao.Fato

@Test("Ligação durante a gravação: fecha o arquivo, avisa e volta quando o sistema recomenda")
func regraDaLigacao() {
    var regra = RegraDaInterrupcao()
    #expect(regra.receber(.microfoneTomado(.ligacaoOuOutroApp)) == [.fecharParte, .avisar(.ligacaoOuOutroApp)])
    #expect(regra.situacao == .interrompida(.ligacaoOuOutroApp))
    // O sistema às vezes repete o aviso: a pessoa não precisa ouvir duas vezes.
    #expect(regra.receber(.microfoneTomado(.ligacaoOuOutroApp)).isEmpty)

    #expect(regra.receber(.microfoneDevolvido(podeVoltar: false)).isEmpty)
    #expect(regra.receber(.microfoneDevolvido(podeVoltar: true)) == [.tentarRetomar])
    regra.retomou()
    #expect(regra.situacao == .gravando)
}

@Test("O que tem conserto na hora é avisado e tentado na hora", arguments: [
    (Fato.fonePerdido, CapturaIOS.Interrupcao.microfoneIndisponivel),
    (.gravadorParou, .microfoneIndisponivel),
    (.servicoReiniciado, .servicoDeAudioReiniciado),
])
private func regraDoConsertoImediato(fato: Fato, motivo: CapturaIOS.Interrupcao) {
    var regra = RegraDaInterrupcao()
    #expect(regra.receber(fato) == [.fecharParte, .avisar(motivo), .tentarRetomar])
}

@Test("Quem pausou não é avisado nem retomado; o arquivo é fechado porque o gravador pode não voltar", arguments: [
    Fato.microfoneTomado(.ligacaoOuOutroApp), .fonePerdido, .servicoReiniciado, .gravadorParou, .appSaiuDeCena,
])
private func regraDaPausa(fato: Fato) {
    var regra = RegraDaInterrupcao()
    regra.pausou()
    #expect(regra.receber(fato) == [.fecharParte])
    #expect(regra.receber(.microfoneDevolvido(podeVoltar: true)).isEmpty)
    #expect(regra.receber(.appVoltou).isEmpty)
    #expect(regra.situacao == .pausada)
}

@Test("Sem entrada, espera ela voltar; trocar de rota com entrada não interrompe")
func regraDaRota() {
    var regra = RegraDaInterrupcao()
    #expect(regra.receber(.rotaMudou(temEntrada: true)).isEmpty)
    #expect(regra.receber(.appSaiuDeCena).isEmpty, "gravar em segundo plano é o caso comum")
    #expect(regra.receber(.rotaMudou(temEntrada: false)) == [.fecharParte, .avisar(.microfoneIndisponivel)])
    #expect(regra.receber(.rotaMudou(temEntrada: true)) == [.tentarRetomar])
    #expect(regra.receber(.microfoneDevolvido(podeVoltar: false)) == [.tentarRetomar])

    // Uma ligação no meio muda o motivo, e volta a valer a recomendação do sistema.
    #expect(regra.receber(.microfoneTomado(.ligacaoOuOutroApp)) == [.avisar(.ligacaoOuOutroApp)])
    #expect(regra.receber(.rotaMudou(temEntrada: true)).isEmpty)
    #expect(regra.receber(.microfoneDevolvido(podeVoltar: false)).isEmpty)
}

@Test("Sem espaço, nada recomeça sozinho")
func regraDoEspaco() {
    var regra = RegraDaInterrupcao()
    #expect(regra.receber(.espacoAcabou) == [.fecharParte, .avisar(.semEspaco)])
    for fato in [Fato.microfoneDevolvido(podeVoltar: true), .rotaMudou(temEntrada: true), .appVoltou,
                 .microfoneTomado(.ligacaoOuOutroApp)] {
        #expect(regra.receber(fato).isEmpty)
    }
    #expect(regra.situacao == .interrompida(.semEspaco))
}

@Test("Retomada recusada em segundo plano é refeita quando o app volta, e só ela")
func regraDaRetomadaPendente() {
    var regra = RegraDaInterrupcao()
    _ = regra.receber(.microfoneTomado(.ligacaoOuOutroApp))
    #expect(regra.receber(.appVoltou).isEmpty, "a ligação ainda não acabou")
    #expect(regra.receber(.microfoneDevolvido(podeVoltar: true)) == [.tentarRetomar])
    regra.naoRetomou()
    #expect(regra.receber(.appVoltou) == [.tentarRetomar])
    regra.retomou()
    #expect(regra.receber(.appVoltou).isEmpty)
}

// MARK: - Junção das partes

/// WAV como o `AVAudioRecorder` escreve: com um bloco de enchimento antes do áudio.
private func wav(_ valor: Int16, amostras: Int, declarado: Int? = nil) -> Data {
    func le(_ v: UInt32) -> [UInt8] { [0, 8, 16, 24].map { UInt8((v >> $0) & 0xFF) } }
    let bits = UInt16(bitPattern: valor)
    var dados = Data()
    for _ in 0..<amostras { dados.append(contentsOf: [UInt8(bits & 0xFF), UInt8(bits >> 8)]) }

    var corpo = Data("WAVEfmt ".utf8)
    corpo.append(contentsOf: le(16) + [1, 0, 1, 0])
    corpo.append(contentsOf: le(16_000) + le(32_000) + [2, 0, 16, 0])
    corpo.append(Data("FLLR".utf8))
    corpo.append(contentsOf: le(8) + [UInt8](repeating: 0, count: 8))
    corpo.append(Data("data".utf8))
    corpo.append(contentsOf: le(UInt32(declarado.map { $0 * 2 } ?? dados.count)))
    corpo.append(dados)
    return Data("RIFF".utf8) + Data(le(declarado == 0 ? 0 : UInt32(corpo.count))) + corpo
}

/// Valores de amostra em sequência, sem repetição: `[1, 2]` é "primeiro a parte 1, depois a 2".
private func sequencia(_ url: URL) throws -> (valores: [Int16], amostras: Int) {
    let arquivo = try AVAudioFile(forReading: url, commonFormat: .pcmFormatInt16, interleaved: true)
    let quadros = AVAudioFrameCount(arquivo.length)
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: arquivo.processingFormat, frameCapacity: quadros))
    try arquivo.read(into: buffer)
    let canal = try #require(buffer.int16ChannelData?[0])
    var valores: [Int16] = []
    for i in 0..<Int(buffer.frameLength) where valores.last != canal[i] { valores.append(canal[i]) }
    return (valores, Int(buffer.frameLength))
}

private func comPasta(_ corpo: (URL) throws -> Void) throws {
    let pasta = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: pasta) }
    try corpo(pasta)
}

@Test("As partes voltam para o microfone.wav na ordem em que foram gravadas")
func juntaPartesNaOrdem() throws {
    try comPasta { pasta in
        let microfone = pasta.appendingPathComponent(Armazenamento.Nome.microfone)
        #expect(try !ContinuacoesDoMicrofone.juntar(em: pasta))
        #expect(ContinuacoesDoMicrofone.proxima(em: pasta).lastPathComponent == "microfone-2.wav")

        try wav(1, amostras: 1_000).write(to: microfone)
        // Dez vem depois de três, embora não na ordem alfabética. A 3 ficou sem cabeçalho fechado.
        try wav(4, amostras: 400).write(to: pasta.appendingPathComponent("microfone-10.wav"))
        try wav(3, amostras: 300, declarado: 0).write(to: pasta.appendingPathComponent("microfone-3.wav"))
        try wav(2, amostras: 200).write(to: pasta.appendingPathComponent("microfone-2.wav"))
        try wav(9, amostras: 0).write(to: pasta.appendingPathComponent("microfone-4.wav"))
        try wav(9, amostras: 900).write(to: pasta.appendingPathComponent("microfone-copia.wav"))
        #expect(ContinuacoesDoMicrofone.proxima(em: pasta).lastPathComponent == "microfone-11.wav")

        #expect(try ContinuacoesDoMicrofone.juntar(em: pasta))

        let final = try sequencia(microfone)
        #expect(final.valores == [1, 2, 3, 4])
        #expect(final.amostras == 1_900)
        #expect(ContinuacoesDoMicrofone.listar(em: pasta).isEmpty)
        #expect(try !ReparoDeWAV.reparar(microfone), "o cabeçalho já tem de estar certo")
        #expect(try !ContinuacoesDoMicrofone.juntar(em: pasta))
        #expect(FileManager.default.fileExists(atPath: pasta.appendingPathComponent("microfone-copia.wav").path))
    }
}

@Test("Junção que parou no meio é refeita sem repetir áudio")
func juntaPartesDepoisDeQueda() throws {
    try comPasta { pasta in
        let microfone = pasta.appendingPathComponent(Armazenamento.Nome.microfone)
        let parte = wav(2, amostras: 500)
        // O app caiu depois de copiar parte dos bytes e antes de atualizar o cabeçalho.
        try (wav(1, amostras: 1_000) + parte.suffix(600)).write(to: microfone)
        try parte.write(to: pasta.appendingPathComponent("microfone-2.wav"))

        #expect(try ContinuacoesDoMicrofone.juntar(em: pasta))
        let final = try sequencia(microfone)
        #expect(final.valores == [1, 2] && final.amostras == 1_500)
    }
}

@Test("A parte que já entrou e não chegou a ser apagada não entra de novo")
func juntaPartesQueJaEntraram() throws {
    try comPasta { pasta in
        let microfone = pasta.appendingPathComponent(Armazenamento.Nome.microfone)
        let parte = pasta.appendingPathComponent("microfone-2.wav")
        try wav(1, amostras: 1_000).write(to: microfone)
        try wav(2, amostras: 500).write(to: parte)
        try ContinuacoesDoMicrofone.juntar(em: pasta)

        // Como o app deixaria a pasta se fechasse logo antes de apagar a parte.
        let recibo = pasta.appendingPathComponent("microfone.juncao")
        let fim = try Data(contentsOf: microfone).count
        try wav(2, amostras: 500).write(to: parte)
        try Data(#"{"parte":"microfone-2.wav","inicio":\#(fim - 1_000),"fim":\#(fim)}"#.utf8).write(to: recibo)

        #expect(try ContinuacoesDoMicrofone.juntar(em: pasta))
        let final = try sequencia(microfone)
        #expect(final.valores == [1, 2] && final.amostras == 1_500)
        #expect(!ContinuacoesDoMicrofone.pendentes(em: pasta))
        #expect(!FileManager.default.fileExists(atPath: recibo.path))
    }
}

@Test("Recibo de uma junção que não terminou não esconde o áudio")
func reciboSemJuncao() throws {
    try comPasta { pasta in
        let microfone = pasta.appendingPathComponent(Armazenamento.Nome.microfone)
        let parte = wav(2, amostras: 500)
        let primeira = wav(1, amostras: 1_000)
        try (primeira + parte.suffix(600)).write(to: microfone)
        try parte.write(to: pasta.appendingPathComponent("microfone-2.wav"))
        try Data(
            #"{"parte":"microfone-2.wav","inicio":\#(primeira.count),"fim":\#(primeira.count + 1_000)}"#.utf8
        ).write(to: pasta.appendingPathComponent("microfone.juncao"))

        try ContinuacoesDoMicrofone.juntar(em: pasta)
        let final = try sequencia(microfone)
        #expect(final.valores == [1, 2] && final.amostras == 1_500)
    }
}

@Test("Queda no meio da cópia não conta a parte duas vezes nem com o primeiro arquivo vazio")
func quedaComPrimeiroArquivoVazio() throws {
    try comPasta { pasta in
        let microfone = pasta.appendingPathComponent(Armazenamento.Nome.microfone)
        let vazia = wav(1, amostras: 0)
        let parte = wav(2, amostras: 500)
        // Declara zero bytes de áudio, mas já tem um pedaço da parte no fim.
        try (vazia + parte.suffix(400)).write(to: microfone)
        try parte.write(to: pasta.appendingPathComponent("microfone-2.wav"))
        try Data(#"{"parte":"microfone-2.wav","inicio":\#(vazia.count),"fim":\#(vazia.count + 1_000)}"#.utf8)
            .write(to: pasta.appendingPathComponent("microfone.juncao"))

        try ReparoDeWAV.reparar(microfone)
        let final = try sequencia(microfone)
        #expect(final.valores == [2] && final.amostras == 500)
    }
}

@Test("Primeiro arquivo que não abre agora não é trocado pela continuação")
func primeiroArquivoTrancado() throws {
    try comPasta { pasta in
        let microfone = pasta.appendingPathComponent(Armazenamento.Nome.microfone)
        try wav(1, amostras: 1_000).write(to: microfone)
        try wav(2, amostras: 500).write(to: pasta.appendingPathComponent("microfone-2.wav"))
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: microfone.path)

        #expect(throws: (any Error).self) { try ContinuacoesDoMicrofone.juntar(em: pasta) }
        #expect(try sequencia(microfone).valores == [1])
        #expect(ContinuacoesDoMicrofone.pendentes(em: pasta))

        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: microfone.path)
        try ContinuacoesDoMicrofone.juntar(em: pasta)
        #expect(try sequencia(microfone).valores == [1, 2])
    }
}

@Test("Junção que falha guarda o que já havia e as partes que faltam")
func juncaoQueFalha() throws {
    try comPasta { pasta in
        let microfone = pasta.appendingPathComponent(Armazenamento.Nome.microfone)
        let trancada = pasta.appendingPathComponent("microfone-3.wav")
        try wav(1, amostras: 1_000).write(to: microfone)
        try wav(2, amostras: 200).write(to: pasta.appendingPathComponent("microfone-2.wav"))
        try wav(3, amostras: 300).write(to: trancada)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: trancada.path)

        #expect(throws: (any Error).self) { try ContinuacoesDoMicrofone.juntar(em: pasta) }
        #expect(try sequencia(microfone).valores == [1, 2])
        #expect(ContinuacoesDoMicrofone.pendentes(em: pasta))

        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: trancada.path)
        try ContinuacoesDoMicrofone.juntar(em: pasta)
        let final = try sequencia(microfone)
        #expect(final.valores == [1, 2, 3] && final.amostras == 1_500)
    }
}

@Test("Arquivo com cabeçalho estragado sai do caminho sem ser apagado")
func cabecalhoEstragadoNaoEApagado() throws {
    try comPasta { pasta in
        let microfone = pasta.appendingPathComponent(Armazenamento.Nome.microfone)
        var estragada = wav(1, amostras: 1_000)
        estragada.replaceSubrange(0..<4, with: Data("????".utf8))
        try estragada.write(to: microfone)
        try wav(2, amostras: 500).write(to: pasta.appendingPathComponent("microfone-2.wav"))
        try estragada.write(to: pasta.appendingPathComponent("microfone-3.wav"))
        try wav(4, amostras: 300).write(to: pasta.appendingPathComponent("microfone-4.wav"))

        try ContinuacoesDoMicrofone.juntar(em: pasta)
        let final = try sequencia(microfone)
        #expect(final.valores == [2, 4] && final.amostras == 800)
        #expect(!ContinuacoesDoMicrofone.pendentes(em: pasta))
        #expect(ContinuacoesDoMicrofone.temIlegivel(em: pasta))
        let postos = try FileManager.default.contentsOfDirectory(at: pasta, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "ilegivel" }
        #expect(postos.count == 2)
        #expect(try postos.allSatisfy { try Data(contentsOf: $0) == estragada })
    }
}

@Test("Recuperar a gravação de um app encerrado junta as partes e conserta o cabeçalho")
func reparoJuntaPartes() throws {
    try comPasta { pasta in
        let microfone = pasta.appendingPathComponent(Armazenamento.Nome.microfone)
        try wav(1, amostras: 16_000).write(to: microfone)
        try wav(2, amostras: 8_000, declarado: 0).write(to: pasta.appendingPathComponent("microfone-2.wav"))

        #expect(try ReparoDeWAV.reparar(microfone))
        #expect(try sequencia(microfone).valores == [1, 2])
        #expect(SessaoGravacao.duracaoDoMicrofone(em: microfone) == 1.5)
    }
}

@Test("Sem um primeiro arquivo que preste, a continuação vira a gravação", arguments: [nil, Data("RIFF".utf8)])
func juntaPartesSemPrimeira(primeiro: Data?) throws {
    try comPasta { pasta in
        let microfone = pasta.appendingPathComponent(Armazenamento.Nome.microfone)
        try primeiro?.write(to: microfone)
        try wav(2, amostras: 700).write(to: pasta.appendingPathComponent("microfone-2.wav"))
        try wav(3, amostras: 300).write(to: pasta.appendingPathComponent("microfone-3.wav"))

        try ReparoDeWAV.reparar(microfone)
        let final = try sequencia(microfone)
        #expect(final.valores == [2, 3] && final.amostras == 1_000)
        #expect(ContinuacoesDoMicrofone.listar(em: pasta).isEmpty)
    }
}

// MARK: - Disco

@Test("O espaço livre é lido mesmo antes de a pasta existir, e a falta dele tem mensagem clara")
func espacoLivreNoDisco() async throws {
    let ausente = URL.temporaryDirectory.appendingPathComponent("nao/existe/\(UUID().uuidString)")
    #expect(try #require(await Armazenamento.espacoLivre(em: ausente)) > 0)
    #expect(ErroCaptura.semEspaco.localizedDescription
        == "Falta espaço no aparelho para gravar. Libere pelo menos 100 MB e tente de novo.")
}
