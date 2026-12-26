import SwiftUI

/// O aviso em exibição: o que aconteceu e, quando dá, o botão que desfaz ou
/// resolve.
struct AvisoView: View {
    let avisos: Avisos
    /// De onde ele entra e para onde a pessoa o arrasta.
    var borda: VerticalEdge = .bottom
    @Environment(\.dynamicTypeSize) private var texto
    @Environment(\.accessibilityReduceMotion) private var reduzirMovimento

    var body: some View {
        Group {
            if let aviso = avisos.atual {
                conteudo(aviso)
                    .padding(.leading, OmuTema.Espaco.largo)
                    .padding(.trailing, temBotao(aviso) ? OmuTema.Espaco.minimo : OmuTema.Espaco.largo)
                    .padding(.vertical, temBotao(aviso) ? OmuTema.Espaco.minimo : OmuTema.Espaco.medio)
                    .frame(maxWidth: 480)
                    .background(
                        OmuTema.superficie,
                        in: RoundedRectangle(cornerRadius: OmuTema.Raio.cartao, style: .continuous)
                    )
                    .shadow(color: .black.opacity(0.16), radius: 16, y: 4)
                    .padding(.horizontal, OmuTema.Espaco.largo)
                    .gesture(DragGesture(minimumDistance: 12).onEnded { gesto in
                        let paraFora = borda == .bottom ? gesto.translation.height : -gesto.translation.height
                        if paraFora > 0 { avisos.dispensar() }
                    })
                    .accessibilityElement(children: .contain)
                    .accessibilityAction(.escape) { avisos.dispensar() }
                    .transition(
                        reduzirMovimento
                            ? .opacity : .move(edge: borda == .bottom ? .bottom : .top).combined(with: .opacity)
                    )
                    .id(aviso.id)
            }
        }
        .animation(OmuTema.Movimento.padrao, value: avisos.atual?.id)
    }

    private func temBotao(_ aviso: Avisos.Aviso) -> Bool {
        aviso.acao != nil || aviso.tom == .erro
    }

    private func conteudo(_ aviso: Avisos.Aviso) -> some View {
        let empilhar = texto.isAccessibilitySize
        let disposicao = empilhar
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: OmuTema.Espaco.medio))
        return disposicao {
            Label {
                Text(aviso.texto)
                    .font(OmuTema.Tipo.apoio.weight(.medium))
                    .foregroundStyle(OmuTema.texto)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(aviso.falado)
            } icon: {
                Image(systemName: aviso.simbolo)
                    .foregroundStyle(cor(aviso.tom))
                    .accessibilityHidden(true)
            }
            .padding(.vertical, temBotao(aviso) ? OmuTema.Espaco.curto : 0)
            if temBotao(aviso) {
                if !empilhar { Spacer(minLength: 0) }
                Button(aviso.acao?.titulo ?? "OK") {
                    if aviso.acao == nil { avisos.dispensar() } else { avisos.executarAcao() }
                }
                .font(OmuTema.Tipo.apoio.weight(.bold))
                .foregroundStyle(OmuTema.destaqueEscuro)
                .padding(.horizontal, OmuTema.Espaco.medio)
                .frame(minHeight: OmuTema.alvoDeToque)
                .contentShape(Rectangle())
                #if os(macOS)
                .buttonStyle(.plain)
                #endif
            }
        }
    }

    private func cor(_ tom: Avisos.Tom) -> Color {
        switch tom {
        case .neutro: OmuTema.textoSecundario
        case .sucesso: OmuTema.sucesso
        case .erro: OmuTema.perigo
        }
    }
}

extension View {
    /// Folhas e telas cheias cobrem o rodapé da raiz: sem isto, o aviso sai
    /// atrás delas, onde ninguém vê. Nelas ele vem do alto, porque embaixo
    /// ficam os botões: "Esvaziar lixeira", "Concluir".
    func comAvisos(_ avisos: Avisos) -> some View {
        overlay(alignment: .top) {
            AvisoView(avisos: avisos, borda: .top).padding(.top, 60)
        }
    }
}

/// O que o app está fazendo por baixo: transcrevendo, baixando.
struct PilulaDeAtividade: View {
    let texto: String

    var body: some View {
        HStack(spacing: OmuTema.Espaco.curto) {
            ProgressView().controlSize(.small)
            Text(texto)
                .font(OmuTema.Tipo.nota.weight(.semibold))
                .foregroundStyle(OmuTema.texto)
                .lineLimit(1)
                .contentTransition(.opacity)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, OmuTema.Espaco.curto)
        .glassEffect(.regular, in: Capsule())
        .accessibilityElement(children: .combine)
    }
}
