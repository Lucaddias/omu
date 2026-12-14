import AppKit

/// Redimensiona a imagem ao carregar para evitar reamostrar milhões de pixels a cada quadro da grade.
enum MiniaturaDeImagem {
    /// Maior lado, em pixels. 720 cobre a faixa do cartão numa tela Retina
    /// larga e ainda assim é 30 vezes menor que uma foto de celular.
    static let ladoMaximo: CGFloat = 720

    static func reduzir(_ imagem: NSImage, ladoMaximo: CGFloat = ladoMaximo) -> NSImage {
        let tamanho = imagem.size
        let maior = max(tamanho.width, tamanho.height)
        guard maior > ladoMaximo, maior > 0 else { return imagem }

        let escala = ladoMaximo / maior
        let novo = NSSize(width: tamanho.width * escala, height: tamanho.height * escala)

        let reduzida = NSImage(size: novo)
        reduzida.lockFocus()
        NSGraphicsContext.current?.imageInterpolation = .high
        imagem.draw(
            in: NSRect(origin: .zero, size: novo),
            from: NSRect(origin: .zero, size: tamanho),
            operation: .copy,
            fraction: 1
        )
        reduzida.unlockFocus()
        return reduzida
    }
}
