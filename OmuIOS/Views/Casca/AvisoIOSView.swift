import SwiftUI

/// O aviso em exibição: o que aconteceu e, quando dá, o botão que desfaz ou
/// resolve.
struct AvisoIOSView: View {
    let avisos: AvisosIOS
    /// De onde ele entra e para onde a pessoa o arrasta.
    var borda: VerticalEdge = .bottom
    @Environment(\.dynamicTypeSize) private var texto
    @Environment(\.accessibilityReduceMotion) private var reduzirMovimento

    var body: some View {
        Group {
            if let aviso = avisos.atual {
                conteudo(aviso)
                    .padding(.leading, OmuIOSTema.Espaco.largo)
                    .padding(.trailing, temBotao(aviso) ? OmuIOSTema.Espaco.minimo : OmuIOSTema.Espaco.largo)
                    .padding(.vertical, temBotao(aviso) ? OmuIOSTema.Espaco.minimo : OmuIOSTema.Espaco.medio)
                    .frame(maxWidth: 480)
                    .background(
                        OmuIOSTema.superficie,
                        in: RoundedRectangle(cornerRadius: OmuIOSTema.Raio.cartao, style: .continuous)
                    )
                    .shadow(color: .black.opacity(0.16), radius: 16, y: 4)
                    .padding(.horizontal, OmuIOSTema.Espaco.largo)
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
        .animation(OmuIOSTema.Movimento.padrao, value: avisos.atual?.id)
    }

    private func temBotao(_ aviso: AvisosIOS.Aviso) -> Bool {
        aviso.acao != nil || aviso.tom == .erro
    }

    private func conteudo(_ aviso: AvisosIOS.Aviso) -> some View {
        let empilhar = texto.isAccessibilitySize
        let disposicao = empilhar
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: OmuIOSTema.Espaco.medio))
        return disposicao {
            Label {
                Text(aviso.texto)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(OmuIOSTema.texto)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(aviso.falado)
            } icon: {
                Image(systemName: aviso.simbolo)
                    .foregroundStyle(cor(aviso.tom))
                    .accessibilityHidden(true)
            }
            .padding(.vertical, temBotao(aviso) ? OmuIOSTema.Espaco.curto : 0)
            if temBotao(aviso) {
                if !empilhar { Spacer(minLength: 0) }
                Button(aviso.acao?.titulo ?? "OK") {
                    if aviso.acao == nil { avisos.dispensar() } else { avisos.executarAcao() }
                }
                .font(.subheadline.weight(.bold))
                .foregroundStyle(OmuIOSTema.destaqueEscuro)
                .padding(.horizontal, OmuIOSTema.Espaco.medio)
                .frame(minHeight: OmuIOSTema.alvoDeToque)
                .contentShape(Rectangle())
            }
        }
    }

    private func cor(_ tom: AvisosIOS.Tom) -> Color {
        switch tom {
        case .neutro: OmuIOSTema.textoSecundario
        case .sucesso: OmuIOSTema.sucesso
        case .erro: OmuIOSTema.perigo
        }
    }
}

extension View {
    /// Folhas e telas cheias cobrem o rodapé da raiz: sem isto, o aviso sai
    /// atrás delas, onde ninguém vê. Nelas ele vem do alto, porque embaixo
    /// ficam os botões: "Esvaziar lixeira", "Concluir".
    func comAvisos(_ avisos: AvisosIOS) -> some View {
        overlay(alignment: .top) {
            AvisoIOSView(avisos: avisos, borda: .top).padding(.top, 60)
        }
    }
}

/// O que o app está fazendo por baixo: transcrevendo, baixando.
struct PilulaDeAtividadeIOS: View {
    let texto: String

    var body: some View {
        HStack(spacing: OmuIOSTema.Espaco.curto) {
            ProgressView().controlSize(.small)
            Text(texto)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(OmuIOSTema.texto)
                .lineLimit(1)
                .contentTransition(.opacity)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, OmuIOSTema.Espaco.curto)
        .glassEffect(.regular, in: Capsule())
        .accessibilityElement(children: .combine)
    }
}
