import SwiftUI

/// Tela sem conteúdo: diz por quê e o que fazer. Sem botão que só repete o
/// que já está na barra.
struct EstadoVazio<Acoes: View>: View {
    let titulo: String
    let mensagem: String
    let simbolo: String
    @ViewBuilder var acoes: () -> Acoes

    var body: some View {
        VStack(spacing: OmuTema.Espaco.largo) {
            Image(systemName: simbolo)
                .font(.system(.largeTitle, weight: .regular))
                .foregroundStyle(OmuTema.destaqueEscuro)
                .accessibilityHidden(true)
            VStack(spacing: OmuTema.Espaco.curto) {
                Text(titulo)
                    .font(OmuTema.Tipo.secao)
                    .foregroundStyle(OmuTema.texto)
                    .accessibilityAddTraits(.isHeader)
                Text(mensagem)
                    .font(OmuTema.Tipo.apoio)
                    .foregroundStyle(OmuTema.textoSecundario)
            }
            .multilineTextAlignment(.center)
            acoes()
        }
        .padding(OmuTema.Espaco.amplo)
        .frame(maxWidth: 420)
    }
}

extension EstadoVazio where Acoes == EmptyView {
    init(titulo: String, mensagem: String, simbolo: String) {
        self.init(titulo: titulo, mensagem: mensagem, simbolo: simbolo) { EmptyView() }
    }
}
