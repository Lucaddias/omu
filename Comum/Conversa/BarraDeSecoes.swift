import SwiftUI

/// Presa no alto enquanto o texto rola: as três seções, a lupa e, com ela
/// aberta, a busca.
struct BarraDeSecoes: View {
    let modelo: ModeloDoDetalhe
    /// Em janela baixa o seletor mora na barra de navegação, e aqui só aparece
    /// a busca.
    let seletorNaBarraDeCima: Bool

    var body: some View {
        VStack(spacing: OmuTema.Espaco.curto) {
            if !seletorNaBarraDeCima {
                HStack(spacing: OmuTema.Espaco.minimo) {
                    #if os(macOS)
                    AbasDaConversa(modelo: modelo)
                    if modelo.secao.temBusca { BotaoDaLupa(modelo: modelo) }
                    Spacer(minLength: 0)
                    #else
                    SeletorDeSecao(modelo: modelo)
                    if modelo.secao.temBusca { BotaoDaLupa(modelo: modelo) }
                    #endif
                }
            }
            if modelo.busca.aberta { BarraDaBusca(modelo: modelo) }
        }
        .padding(.leading, OmuTema.Espaco.pagina)
        .padding(.trailing, OmuTema.Espaco.medio)
        .padding(.vertical, OmuTema.Espaco.curto)
        .larguraDeLeitura()
        .background(OmuTema.fundo)
        .overlay(alignment: .bottom) {
            OmuTema.borda.opacity(0.5).frame(height: 0.5)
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
                HStack(spacing: OmuTema.Espaco.curto) {
                    Text(modelo.secao.titulo).font(OmuTema.Tipo.destaque)
                    Image(systemName: "chevron.up.chevron.down").font(OmuTema.Tipo.nota.weight(.semibold))
                }
                .foregroundStyle(OmuTema.destaqueEscuro)
                .frame(maxWidth: .infinity, minHeight: OmuTema.alvoDeToque, alignment: .leading)
                .contentShape(.rect)
            }
            .accessibilityLabel("Seção")
            .accessibilityValue(modelo.secao.titulo)
        } else {
            seletor.pickerStyle(.segmented).labelsHidden()
        }
    }

    private var seletor: some View {
        Picker("Seção", selection: $modelo.secao) {
            ForEach(SecaoDaConversa.todas, id: \.self) { Text($0.titulo).tag($0) }
        }
    }
}

#if os(macOS)
/// O controle segmentado do sistema não encolhe depois de desenhado largo, e a última aba sai da janela.
private struct AbasDaConversa: View {
    let modelo: ModeloDoDetalhe
    @Namespace private var marca

    var body: some View {
        ViewThatFits(in: .horizontal) {
            abas(folga: 14)
            abas(folga: 10)
            abas(folga: 6)
        }
        .animation(OmuTema.Movimento.rapido, value: modelo.secao)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Seção".localized)
    }

    private func abas(folga: CGFloat) -> some View {
        HStack(spacing: 0) {
            ForEach(SecaoDaConversa.todas, id: \.self) { secao in
                let escolhida = modelo.secao == secao
                Button { modelo.secao = secao } label: {
                    // O peso maior já reserva o lugar dele: trocar de aba não empurra as outras.
                    Text(secao.titulo)
                        .fontWeight(.semibold)
                        .hidden()
                        .overlay {
                            Text(secao.titulo)
                                .fontWeight(escolhida ? .semibold : .regular)
                                .foregroundStyle(escolhida ? OmuTema.texto : OmuTema.textoSecundario)
                        }
                        .font(OmuTema.Tipo.apoio)
                        .fixedSize()
                        .padding(.horizontal, folga)
                        .frame(height: 26)
                        .background {
                            if escolhida {
                                Capsule()
                                    .fill(OmuTema.escolhida)
                                    .shadow(color: .black.opacity(0.12), radius: 1, y: 0.5)
                                    .matchedGeometryEffect(id: "marca", in: marca)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(escolhida ? .isSelected : [])
            }
        }
        .padding(3)
        .background(OmuTema.superficieSuave, in: Capsule())
    }
}
#endif

struct BotaoDaLupa: View {
    let modelo: ModeloDoDetalhe

    var body: some View {
        Button {
            withAnimation(OmuTema.Movimento.padrao) {
                modelo.busca.aberta ? modelo.fecharBusca() : modelo.abrirBusca()
            }
        } label: {
            Image(systemName: "magnifyingglass")
                .font(OmuTema.Tipo.leitura.weight(.medium))
                .foregroundStyle(OmuTema.destaqueEscuro)
                .frame(width: OmuTema.alvoDeToque, height: OmuTema.alvoDeToque)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(modelo.busca.aberta ? "Fechar a busca".localized : "Buscar nesta conversa".localized)
    }
}

/// "2 de 5", com setas de uma ocorrência à outra.
struct BarraDaBusca: View {
    let modelo: ModeloDoDetalhe
    @FocusState private var digitando: Bool

    private var busca: BuscaNaConversa { modelo.busca }

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: OmuTema.Espaco.curto) {
                TextField(
                    "Buscar em %@".localized(modelo.secao.titulo.lowercased()),
                    text: Binding { busca.termo } set: { novo in
                        guard novo != busca.termo else { return }
                        busca.termo = novo
                        modelo.procurar(esperando: .milliseconds(220))
                    }
                )
                .focused($digitando)
                .submitLabel(.search)
                #if os(macOS)
                .textFieldStyle(.plain)
                .onExitCommand { modelo.fecharBusca() }
                #endif
                .autocorrectionDisabled()
                .onSubmit { modelo.irParaOcorrencia(1) }
                contagem
            }
            .font(OmuTema.Tipo.apoio)
            .padding(.horizontal, OmuTema.Espaco.medio)
            .frame(minHeight: 38)
            .background(OmuTema.superficieSuave, in: .rect(cornerRadius: OmuTema.Raio.controle))

            seta("chevron.up", nome: "Ocorrência anterior".localized, passo: -1)
            seta("chevron.down", nome: "Próxima ocorrência".localized, passo: 1)
            Button {
                withAnimation(OmuTema.Movimento.padrao) { modelo.fecharBusca() }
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
            Text(busca.atual.map { "%d de %d".localized($0 + 1, total) } ?? "Nada aqui".localized)
                .font(OmuTema.Tipo.nota.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(OmuTema.textoSecundario)
                .lineLimit(1)
                .fixedSize()
                .accessibilityLabel(
                    busca.atual.map { "Ocorrência %d de %d".localized($0 + 1, total) }
                        ?? "Nenhuma ocorrência em %@".localized(modelo.secao.titulo)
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
            .font(OmuTema.Tipo.nota.weight(.bold))
            .foregroundStyle(OmuTema.destaqueEscuro)
            .frame(width: OmuTema.alvoDeToque, height: OmuTema.alvoDeToque)
            .contentShape(.rect)
    }
}
