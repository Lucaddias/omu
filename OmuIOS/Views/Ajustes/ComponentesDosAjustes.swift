import SwiftUI

struct TelaDeAjustes<Conteudo: View>: View {
    @ViewBuilder var conteudo: () -> Conteudo

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OmuIOSTema.Espaco.secao, content: conteudo)
                .padding(OmuIOSTema.Espaco.pagina)
                .larguraDeLeitura()
        }
        .foregroundStyle(OmuIOSTema.texto)
        .fundoOmu()
    }
}

struct GrupoDeAjustes<Conteudo: View>: View {
    let titulo: String
    let conteudo: Conteudo

    init(_ titulo: String, @ViewBuilder conteudo: () -> Conteudo) {
        self.titulo = titulo
        self.conteudo = conteudo()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: OmuIOSTema.Espaco.curto) {
            Text(titulo)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(OmuIOSTema.textoSecundario)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 0) {
                Group(subviews: conteudo) { linhas in
                    ForEach(linhas) { linha in
                        if linha.id != linhas.first?.id {
                            OmuIOSTema.borda.opacity(0.5)
                                .frame(height: 0.5)
                                .accessibilityHidden(true)
                        }
                        linha
                    }
                }
            }
            .padding(.horizontal, OmuIOSTema.Espaco.largo)
            .cartaoOmu()
        }
    }
}

struct LinhaDeAjustes: View {
    let titulo: String
    var simbolo: String?
    var valor: String?
    var temSeta = false
    @Environment(\.dynamicTypeSize) private var tamanho

    init(_ titulo: String, simbolo: String? = nil, valor: String? = nil, temSeta: Bool = false) {
        self.titulo = titulo
        self.simbolo = simbolo
        self.valor = valor
        self.temSeta = temSeta
    }

    var body: some View {
        HStack(spacing: OmuIOSTema.Espaco.medio) {
            if let simbolo {
                Image(systemName: simbolo)
                    .foregroundStyle(OmuIOSTema.destaqueEscuro)
                    .frame(minWidth: 30)
                    .accessibilityHidden(true)
            }
            let layout = tamanho.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: OmuIOSTema.Espaco.minimo))
                : AnyLayout(HStackLayout(spacing: OmuIOSTema.Espaco.curto))
            layout {
                Text(titulo)
                    .foregroundStyle(OmuIOSTema.texto)
                    .fixedSize(horizontal: false, vertical: true)
                if let valor {
                    if !tamanho.isAccessibilitySize { Spacer(minLength: 0) }
                    Text(valor)
                        .font(.subheadline)
                        .foregroundStyle(OmuIOSTema.textoSecundario)
                        .multilineTextAlignment(tamanho.isAccessibilitySize ? .leading : .trailing)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if temSeta {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(OmuIOSTema.textoSecundario)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, OmuIOSTema.Espaco.medio)
        .frame(minHeight: OmuIOSTema.alvoDeToque)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct ExplicacaoDeAjustes: View {
    let texto: String
    var erro = false

    init(_ texto: String, erro: Bool = false) {
        self.texto = texto
        self.erro = erro
    }

    var body: some View {
        Text(texto)
            .font(.subheadline)
            .foregroundStyle(erro ? OmuIOSTema.perigo : OmuIOSTema.textoSecundario)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct RodapeDosAjustes<Conteudo: View>: View {
    @ViewBuilder var conteudo: () -> Conteudo

    var body: some View {
        VStack(spacing: OmuIOSTema.Espaco.curto, content: conteudo)
            .padding(.horizontal, OmuIOSTema.Espaco.pagina)
            .padding(.vertical, OmuIOSTema.Espaco.curto)
            .larguraDeLeitura()
            .background(OmuIOSTema.fundo)
    }
}
