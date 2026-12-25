import SwiftUI
import Testing
import UIKit
@testable import OmuIOS

/// A imagem de lançamento é um PNG, e o quadro seguinte é desenhado em código.
/// Se a bola mudar e a imagem não, a abertura dá um pulo de cor.
///
/// No simulador a tela de lançamento ainda sai mais vermelha que o app: ele
/// guarda a foto dela com números sRGB e a lê como P3. O PNG está certo.
@MainActor
struct ImagemDeLancamentoTests {
    /// Para gerar de novo: rode com `TEST_RUNNER_OMU_LANCAMENTO` apontando para
    /// `OmuIOS/Assets.xcassets/BolaDeAbertura.imageset`.
    @Test func aImagemEhABolaDoApp() throws {
        if let pasta = ProcessInfo.processInfo.environment["OMU_LANCAMENTO"] {
            for escala in [2, 3] {
                let dados = try #require(try desenhar(escala: CGFloat(escala)).pngData())
                try dados.write(to: URL(fileURLWithPath: pasta).appendingPathComponent("BolaDeAbertura@\(escala)x.png"))
            }
            return
        }
        let lancamento = try #require(UIImage(named: "BolaDeAbertura"))
        #expect(lancamento.size == CGSize(width: TelaDeAberturaIOS.diametro, height: TelaDeAberturaIOS.diametro))
        let diferenca = try diferencaMedia(lancamento, desenhar(escala: 3))
        #expect(diferenca < 0.006, "A bola mudou: gere a imagem de lançamento de novo.")
    }

    private func desenhar(escala: CGFloat) throws -> UIImage {
        let desenho = ImageRenderer(content: BolaDoPapagaio(diametro: TelaDeAberturaIOS.diametro))
        desenho.scale = escala
        return try #require(desenho.uiImage)
    }

    /// De 0 (iguais) a 1, na média de todos os canais.
    private func diferencaMedia(_ a: UIImage, _ b: UIImage) throws -> Double {
        let (x, y) = (try pixels(a), try pixels(b))
        let soma = zip(x, y).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
        return Double(soma) / Double(x.count) / 255
    }

    private func pixels(_ imagem: UIImage) throws -> [UInt8] {
        let lado = 168
        var dados = [UInt8](repeating: 0, count: lado * lado * 4)
        let contexto = try #require(CGContext(
            data: &dados, width: lado, height: lado, bitsPerComponent: 8, bytesPerRow: lado * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        contexto.draw(try #require(imagem.cgImage), in: CGRect(x: 0, y: 0, width: lado, height: lado))
        return dados
    }
}
