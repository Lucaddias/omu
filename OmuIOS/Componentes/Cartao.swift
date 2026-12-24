import SwiftUI

extension View {
    /// Superfície para ação, estado ou aparte. Texto corrido não vai em
    /// cartão: caixa em volta de tudo cansa e não destaca nada.
    func cartaoOmu(
        raio: CGFloat = OmuIOSTema.Raio.cartao,
        fundo: Color = OmuIOSTema.superficie
    ) -> some View {
        background(fundo, in: RoundedRectangle(cornerRadius: raio, style: .continuous))
    }

    /// Limita a linha de texto no iPad e em paisagem, centralizando a folga.
    func larguraDeLeitura(_ maxima: CGFloat = OmuIOSTema.Largura.leitura) -> some View {
        frame(maxWidth: maxima, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
    }

    /// Lista e formulário na paleta do app, sem o cinza frio do sistema.
    func fundoOmu() -> some View {
        scrollContentBackground(.hidden)
            .background(OmuIOSTema.fundo.ignoresSafeArea())
    }

    /// Fundo das linhas de `List` e `Form`.
    func linhaOmu() -> some View {
        listRowBackground(OmuIOSTema.superficie)
    }
}
