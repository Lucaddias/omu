import SwiftUI

/// O texto de uma fala, nota ou parte do resumo, com o termo buscado e a
/// palavra que está sendo dita marcados.
enum TextoMarcado {
    /// `faixas`: ocorrências do termo; `atual`: aquela em que a busca parou.
    /// As posições são em bytes UTF-8.
    static func montar(
        _ texto: String, faixas: [Range<Int>] = [], atual: Range<Int>? = nil, palavra: Range<Int>? = nil
    ) -> AttributedString {
        var marcado = AttributedString(texto)
        guard !faixas.isEmpty || palavra != nil else { return marcado }

        func aplicar(_ faixa: Range<Int>, _ mudar: (inout AttributedSubstring) -> Void) {
            let bytes = texto.utf8
            guard faixa.upperBound <= bytes.count else { return }
            let de = bytes.index(texto.startIndex, offsetBy: faixa.lowerBound)
            let ate = bytes.index(texto.startIndex, offsetBy: faixa.upperBound)
            guard let alvo = Range(de..<ate, in: marcado) else { return }
            mudar(&marcado[alvo])
        }

        if let palavra {
            aplicar(palavra) {
                $0.backgroundColor = OmuIOSTema.destaqueSuave
                $0.foregroundColor = OmuIOSTema.destaqueEscuro
            }
        }
        for faixa in faixas {
            aplicar(faixa) {
                $0.inlinePresentationIntent = .stronglyEmphasized
                $0.backgroundColor = faixa == atual ? OmuIOSTema.preenchimentoPrimario : OmuIOSTema.destaqueSuave
                $0.foregroundColor = faixa == atual ? OmuIOSTema.textoSobrePrimario : OmuIOSTema.destaqueEscuro
            }
        }
        return marcado
    }
}
