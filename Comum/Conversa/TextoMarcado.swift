import SwiftUI

/// O texto de uma fala, nota ou parte do resumo, com o termo buscado, a
/// palavra que está sendo dita e as duvidosas marcados.
enum TextoMarcado {
    /// `faixas`: ocorrências do termo; `atual`: aquela em que a busca parou.
    /// As posições são em bytes UTF-8.
    static func montar(
        _ texto: String, faixas: [Range<Int>] = [], atual: Range<Int>? = nil, palavra: Range<Int>? = nil,
        duvidosas: [Range<Int>] = []
    ) -> AttributedString {
        var marcado = AttributedString(texto)
        guard !faixas.isEmpty || palavra != nil || !duvidosas.isEmpty else { return marcado }

        func aplicar(_ faixa: Range<Int>, _ mudar: (inout AttributedSubstring) -> Void) {
            let bytes = texto.utf8
            guard faixa.upperBound <= bytes.count else { return }
            let de = bytes.index(texto.startIndex, offsetBy: faixa.lowerBound)
            let ate = bytes.index(texto.startIndex, offsetBy: faixa.upperBound)
            guard let alvo = Range(de..<ate, in: marcado) else { return }
            mudar(&marcado[alvo])
        }

        for duvidosa in duvidosas {
            aplicar(duvidosa) {
                $0.backgroundColor = OmuTema.aviso.opacity(0.16)
                $0.underlineStyle = Text.LineStyle(pattern: .dot, color: OmuTema.aviso)
            }
        }
        if let palavra {
            aplicar(palavra) {
                $0.backgroundColor = OmuTema.destaqueSuave
                $0.foregroundColor = OmuTema.destaqueEscuro
            }
        }
        for faixa in faixas {
            aplicar(faixa) {
                $0.inlinePresentationIntent = .stronglyEmphasized
                $0.backgroundColor = faixa == atual ? OmuTema.preenchimentoPrimario : OmuTema.destaqueSuave
                $0.foregroundColor = faixa == atual ? OmuTema.textoSobrePrimario : OmuTema.destaqueEscuro
            }
        }
        return marcado
    }
}
