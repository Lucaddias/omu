import Foundation
import MetricasDeAvaliacao
import PapagaioCore

/// Reproduz o WAV ainda aberto do gravador sem acessar o microfone ou o banco do app.
@MainActor
enum PreviaApple {
    struct Marca: Codable {
        let palavra: String
        let inicio: Double
        let fim: Double
        let pausaAntes: Double?
        var atrasoMS: Double?
    }

    static func executar(pasta: URL) async throws -> Bool {
        let idioma = Locale(identifier: "pt_BR")
        guard await TranscricaoApple.idiomaInstalado(idioma) != nil else {
            throw CocoaError(.featureUnsupported)
        }
        var marcas = try JSONDecoder().decode(
            [Marca].self, from: Data(contentsOf: pasta.appendingPathComponent("marcas.json"))
        )
        let audio = try Data(contentsOf: pasta.appendingPathComponent("audio.raw"))
        guard !marcas.isEmpty, Set(marcas.map(\.palavra)).count == marcas.count,
              audio.count.isMultiple(of: 2),
              marcas.allSatisfy({ !$0.palavra.isEmpty && $0.inicio >= 0 && $0.fim > $0.inicio &&
                  $0.fim <= Double(audio.count) / 32_000 && (0...60).contains($0.pausaAntes ?? 0) }),
              zip(marcas, marcas.dropFirst()).allSatisfy({ $0.fim <= $1.inicio }) else { throw CocoaError(.fileReadCorruptFile) }
        let url = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        var cabecalho = Data("RIFF".utf8)
        cabecalho.append(contentsOf: [0, 0, 0, 0])
        cabecalho.append(Data("WAVEfmt ".utf8))
        cabecalho.append(contentsOf: [16, 0, 0, 0, 1, 0, 1, 0, 128, 62, 0, 0, 0, 125, 0, 0, 2, 0, 16, 0])
        cabecalho.append(Data("data".utf8))
        cabecalho.append(contentsOf: [0, 0, 0, 0])
        try cabecalho.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let arquivo = try FileHandle(forWritingTo: url)
        defer { try? arquivo.close() }
        try arquivo.seekToEnd()
        let inicio = ContinuousClock.now
        let pausas = marcas.compactMap { marca -> (amostra: Int, segundos: Double)? in
            guard let pausa = marca.pausaAntes, pausa > 0 else { return nil }
            return (Int((marca.inicio * 16_000).rounded()), pausa)
        }
        var pausado = false
        var tempoPausado = 0.0
        let leitura = Task {
            try await TranscricaoApple.acompanhar(url, locale: idioma) { texto, _ in
                guard !pausado else { return }
                let tempo = (ContinuousClock.now - inicio).components
                let agora = Double(tempo.seconds) + Double(tempo.attoseconds) / 1e18 - tempoPausado
                let palavras = Set(NormalizacaoDeTexto.palavras(texto))
                for i in marcas.indices where marcas[i].atrasoMS == nil && agora >= marcas[i].inicio {
                    if palavras.contains(marcas[i].palavra) {
                        marcas[i].atrasoMS = max(0, (agora - marcas[i].fim) * 1000)
                    }
                }
            }
        }
        defer { leitura.cancel() }
        // Entrega 20 ms por vez, após o instante em que essas amostras existiriam.
        let dados = audio + Data(count: 32_000 * 3)
        var posicao = 0
        for limite in pausas + [(amostra: dados.count / 2, segundos: 0)] {
            while posicao < limite.amostra * 2 {
                let fim = min(posicao + 640, limite.amostra * 2)
                let instante = inicio + .seconds(Double(fim) / 32_000 + tempoPausado)
                try await Task.sleep(until: instante, clock: .continuous)
                try arquivo.write(contentsOf: dados[posicao..<fim])
                posicao = fim
            }
            if limite.segundos > 0 {
                pausado = true
                let parada = ContinuousClock.now
                try await Task.sleep(for: .seconds(limite.segundos))
                let duracao = (ContinuousClock.now - parada).components
                tempoPausado += Double(duracao.seconds) + Double(duracao.attoseconds) / 1e18
                pausado = false
            }
        }
        leitura.cancel()
        do { try await leitura.value } catch is CancellationError {}
        let atrasos = marcas.compactMap(\.atrasoMS).sorted()
        print(String(decoding: try JSONEncoder().encode(marcas), as: UTF8.self))
        print("Reconhecidas: \(atrasos.count)/\(marcas.count)")
        guard let maximo = atrasos.last else { return false }
        let p50 = atrasos[(atrasos.count - 1) / 2]
        let p95 = atrasos[Int(ceil(Double(atrasos.count) * 0.95)) - 1]
        print(String(format: "p50 %.1f ms · p95 %.1f ms · máximo %.1f ms", p50, p95, maximo))
        return atrasos.count == marcas.count && maximo <= 2000
    }
}
