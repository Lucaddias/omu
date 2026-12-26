import CoreGraphics

/// Quanto cabe de cada coisa na janela, que desce até caber em meia tela de um MacBook.
enum MedidasDaJanela {
    static let largura: CGFloat = 700
    static let altura: CGFloat = 540
    /// Abaixo disto a barra lateral sai, para a lista e a conversa caberem lado a lado.
    static let comBarra: CGFloat = 900
    static let conversa: CGFloat = 420
    static let lista: ClosedRange<CGFloat> = 240...440

    /// A largura que a pessoa escolheu para a lista, enquanto a conversa couber ao lado.
    static func lista(escolhida: CGFloat, em disponivel: CGFloat) -> CGFloat {
        let limite = max(lista.lowerBound, min(lista.upperBound, disponivel - conversa))
        return min(max(escolhida, lista.lowerBound), limite)
    }
}

/// A barra lateral sai quando a janela estreita e volta quando alarga. Quem a escondeu, ou a abriu na janela
/// estreita, continua mandando.
struct RecolhimentoDaBarra: Equatable {
    private(set) var sozinha = false

    /// `nil`: a barra fica como está. `antes` é 0 na primeira medida.
    mutating func mudou(de antes: CGFloat, para agora: CGFloat, aberta: Bool) -> Bool? {
        let limite = MedidasDaJanela.comBarra
        if agora < limite, antes == 0 || antes >= limite, aberta {
            sozinha = true
            return false
        }
        if agora >= limite, sozinha {
            sozinha = false
            return true
        }
        return nil
    }

    /// A pessoa mexeu na barra: deixa de ser coisa da janela.
    mutating func aPessoaAbriu() { sozinha = false }
}
