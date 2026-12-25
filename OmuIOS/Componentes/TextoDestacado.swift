import SwiftUI

extension Text {
    /// O texto com cada ocorrência do termo marcada, sem diferenciar caixa
    /// nem acento. A marca usa peso e fundo: cor sozinha não basta.
    init(_ texto: String, destacando termo: String) {
        var atribuido = AttributedString(texto)
        let limpo = termo.trimmingCharacters(in: .whitespacesAndNewlines)
        var inicio = texto.startIndex
        while !limpo.isEmpty, inicio < texto.endIndex,
              let achado = texto.range(
                of: limpo, options: [.caseInsensitive, .diacriticInsensitive], range: inicio..<texto.endIndex
              ) {
            if let faixa = Range(achado, in: atribuido) {
                atribuido[faixa].inlinePresentationIntent = .stronglyEmphasized
                atribuido[faixa].backgroundColor = OmuIOSTema.destaqueSuave
                atribuido[faixa].foregroundColor = OmuIOSTema.destaqueEscuro
            }
            inicio = achado.upperBound
        }
        self.init(atribuido)
    }
}
