import SwiftUI

/// Presa no alto enquanto o texto rola: as três seções, a lupa e, com ela
/// aberta, a busca.
struct BarraDeSecoes: View {
    let modelo: ModeloDoDetalhe
    /// Em janela baixa o seletor mora na barra de navegação, e aqui só aparece
    /// a busca.
    let seletorNaBarraDeCima: Bool

    var body: some View {
        VStack(spacing: OmuIOSTema.Espaco.curto) {
            if !seletorNaBarraDeCima {
                HStack(spacing: OmuIOSTema.Espaco.minimo) {
                    SeletorDeSecao(modelo: modelo)
                    BotaoDaLupa(modelo: modelo)
                }
            }
            if modelo.busca.aberta { BarraDaBusca(modelo: modelo) }
        }
        .padding(.leading, OmuIOSTema.Espaco.pagina)
        .padding(.trailing, OmuIOSTema.Espaco.medio)
        .padding(.vertical, OmuIOSTema.Espaco.curto)
        .larguraDeLeitura()
        .background(OmuIOSTema.fundo)
        .overlay(alignment: .bottom) {
            OmuIOSTema.borda.opacity(0.5).frame(height: 0.5)
        }
    }
}

struct SeletorDeSecao: View {
    @Bindable var modelo: ModeloDoDetalhe
    @Environment(\.dynamicTypeSize) private var tamanhoDoTexto

    var body: some View {
        if tamanhoDoTexto.isAccessibilitySize {
            // O controle segmentado não cresce com o texto.
            Menu {
                seletor.pickerStyle(.inline)
            } label: {
                HStack(spacing: OmuIOSTema.Espaco.curto) {
                    Text(modelo.secao.titulo).font(.headline)
                    Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.semibold))
                }
                .foregroundStyle(OmuIOSTema.destaqueEscuro)
                .frame(maxWidth: .infinity, minHeight: OmuIOSTema.alvoDeToque, alignment: .leading)
                .contentShape(.rect)
            }
            .accessibilityLabel("Seção")
            .accessibilityValue(modelo.secao.titulo)
        } else {
            seletor.pickerStyle(.segmented)
        }
    }

    private var seletor: some View {
        Picker("Seção", selection: $modelo.secao) {
            ForEach(SecaoDoDetalhe.todas, id: \.self) { Text($0.titulo).tag($0) }
        }
    }
}

struct BotaoDaLupa: View {
    let modelo: ModeloDoDetalhe

    var body: some View {
        Button {
            withAnimation(OmuIOSTema.Movimento.padrao) {
                modelo.busca.aberta ? modelo.fecharBusca() : modelo.abrirBusca()
            }
        } label: {
            Image(systemName: "magnifyingglass")
                .font(.body.weight(.medium))
                .foregroundStyle(OmuIOSTema.destaqueEscuro)
                .frame(width: OmuIOSTema.alvoDeToque, height: OmuIOSTema.alvoDeToque)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(modelo.busca.aberta ? "Fechar a busca" : "Buscar nesta conversa")
    }
}

/// "2 de 5", com setas de uma ocorrência à outra.
struct BarraDaBusca: View {
    let modelo: ModeloDoDetalhe
    @FocusState private var digitando: Bool

    private var busca: BuscaNaConversa { modelo.busca }

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: OmuIOSTema.Espaco.curto) {
                TextField(
                    "Buscar em \(modelo.secao.titulo.lowercased())",
                    text: Binding { busca.termo } set: { novo in
                        guard novo != busca.termo else { return }
                        busca.termo = novo
                        modelo.procurar(esperando: .milliseconds(220))
                    }
                )
                .focused($digitando)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .onSubmit { modelo.irParaOcorrencia(1) }
                contagem
            }
            .font(.subheadline)
            .padding(.horizontal, OmuIOSTema.Espaco.medio)
            .frame(minHeight: 38)
            .background(OmuIOSTema.superficieSuave, in: .rect(cornerRadius: OmuIOSTema.Raio.controle))

            seta("chevron.up", nome: "Ocorrência anterior", passo: -1)
            seta("chevron.down", nome: "Próxima ocorrência", passo: 1)
            Button {
                withAnimation(OmuIOSTema.Movimento.padrao) { modelo.fecharBusca() }
            } label: {
                simbolo("xmark")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Fechar a busca")
        }
        // Quem chegou pela busca já digitou: aí o teclado só atrapalharia.
        .onAppear { digitando = busca.termo.isEmpty }
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    @ViewBuilder
    private var contagem: some View {
        if busca.procurou {
            let total = busca.ocorrencias.count
            Text(busca.atual.map { "\($0 + 1) de \(total)" } ?? "Nada aqui")
                .font(.footnote.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(OmuIOSTema.textoSecundario)
                .lineLimit(1)
                .fixedSize()
                .accessibilityLabel(
                    busca.atual.map { "Ocorrência \($0 + 1) de \(total)" } ?? "Nenhuma ocorrência em \(modelo.secao.titulo)"
                )
        }
    }

    private func seta(_ nome: String, nome rotulo: String, passo: Int) -> some View {
        Button { modelo.irParaOcorrencia(passo) } label: { simbolo(nome) }
            .buttonStyle(.plain)
            .disabled(busca.ocorrencias.count < 2)
            .opacity(busca.ocorrencias.count < 2 ? 0.35 : 1)
            .accessibilityLabel(rotulo)
    }

    private func simbolo(_ nome: String) -> some View {
        Image(systemName: nome)
            .font(.footnote.weight(.bold))
            .foregroundStyle(OmuIOSTema.destaqueEscuro)
            .frame(width: OmuIOSTema.alvoDeToque, height: OmuIOSTema.alvoDeToque)
            .contentShape(.rect)
    }
}
