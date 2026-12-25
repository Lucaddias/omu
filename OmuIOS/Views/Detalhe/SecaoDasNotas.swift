import PapagaioCore
import SwiftUI

/// O campo no alto e, embaixo, as notas na ordem do áudio.
struct SecaoDasNotas: View {
    let modelo: ModeloDoDetalhe

    enum Campo: Hashable { case nova, edicao(UUID) }
    @FocusState private var campo: Campo?

    private var notas: NotasDoDetalhe { modelo.notas }

    var body: some View {
        VStack(alignment: .leading, spacing: OmuIOSTema.Espaco.medio) {
            if modelo.podeEditar {
                CampoDeNota(modelo: modelo, campo: $campo)
            } else {
                Label("Conversa da equipe: as notas são feitas no Ōmu do Mac.", systemImage: "lock")
                    .font(.footnote)
                    .foregroundStyle(OmuIOSTema.textoSecundario)
            }
            if !notas.carregadas {
                Esqueleto(linhas: 3).padding(.top, OmuIOSTema.Espaco.curto)
            } else if notas.lista.isEmpty {
                vazio
            } else {
                lista
            }
        }
        .paginaDoDetalhe()
        .animation(OmuIOSTema.Movimento.padrao, value: notas.lista.map(\.id))
        .onAppear { if notas.instanteDoRascunho != nil { campo = .nova } }
        .onChange(of: campo) { antes, agora in
            if case .edicao = antes, agora != antes { notas.confirmarEdicao() }
            if agora == .nova { modelo.rolar(ate: .topoDaSecao, animada: true) }
        }
    }

    private var lista: some View {
        VStack(spacing: 0) {
            ForEach(notas.lista) { nota in
                LinhaDaNota(modelo: modelo, nota: nota, campo: $campo)
                    .id(nota.id)
                    .transition(.opacity)
                if nota.id != notas.lista.last?.id {
                    OmuIOSTema.borda.opacity(0.5).frame(height: 0.5)
                }
            }
        }
    }

    private var vazio: some View {
        Text("Cada nota fica presa ao ponto do áudio em que você começou a escrever. Depois, tocar no tempo leva de volta para lá.")
            .font(.subheadline)
            .foregroundStyle(OmuIOSTema.textoSecundario)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, OmuIOSTema.Espaco.minimo)
    }
}

/// "Anotar em 01:20". O tempo acompanha o áudio até o primeiro caractere, e aí
/// fica parado: é dele que a nota fala.
private struct CampoDeNota: View {
    let modelo: ModeloDoDetalhe
    @FocusState.Binding var campo: SecaoDasNotas.Campo?

    private var notas: NotasDoDetalhe { modelo.notas }

    var body: some View {
        @Bindable var notas = modelo.notas
        VStack(alignment: .leading, spacing: OmuIOSTema.Espaco.minimo) {
            InstanteDaNota(modelo: modelo)
            TextField(
                "Nota", text: $notas.rascunho,
                prompt: Text("Escreva o que importa").foregroundStyle(OmuIOSTema.textoSecundario), axis: .vertical
            )
                .font(.body)
                .lineLimit(1...6)
                .focused($campo, equals: .nova)
                .accessibilityLabel("Nova nota")
                .frame(minHeight: OmuIOSTema.alvoDeToque, alignment: .leading)
            if !notas.rascunhoVazio {
                Button("Guardar nota") { notas.guardarRascunho() }
                    .buttonStyle(.omuPrincipal(larguraTotal: true))
                    .padding(.top, OmuIOSTema.Espaco.minimo)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, OmuIOSTema.Espaco.largo)
        .padding(.top, OmuIOSTema.Espaco.medio)
        .padding(.bottom, notas.rascunhoVazio ? OmuIOSTema.Espaco.minimo : OmuIOSTema.Espaco.medio)
        .background(OmuIOSTema.superficieSuave, in: .rect(cornerRadius: OmuIOSTema.Raio.cartao))
        .contentShape(.rect)
        .onTapGesture { campo = .nova }
        .animation(OmuIOSTema.Movimento.rapido, value: notas.rascunhoVazio)
    }
}

/// À parte porque muda a cada segundo com o áudio correndo.
private struct InstanteDaNota: View {
    let modelo: ModeloDoDetalhe

    var body: some View {
        let instante = modelo.notas.instanteDoRascunho ?? TimeInterval(modelo.escuta.segundo)
        Label {
            Text("Anotar em \(FormatadorDeTempoIOS.relogio(instante))").monospacedDigit()
        } icon: {
            Image(systemName: modelo.notas.instanteDoRascunho == nil ? "bookmark" : "bookmark.fill")
        }
        .font(.system(.footnote, design: .rounded, weight: .semibold))
        .foregroundStyle(OmuIOSTema.destaqueEscuro)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Anotar em \(FormatadorDeTempoIOS.falado(instante))")
    }
}

private struct LinhaDaNota: View {
    let modelo: ModeloDoDetalhe
    let nota: NotaDaConversa
    @FocusState.Binding var campo: SecaoDasNotas.Campo?

    @Environment(\.dynamicTypeSize) private var tamanhoDoTexto
    private var notas: NotasDoDetalhe { modelo.notas }
    private var editando: Bool { notas.emEdicao == nota.id }

    var body: some View {
        let disposicao = tamanhoDoTexto.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(alignment: .top, spacing: OmuIOSTema.Espaco.medio))
        disposicao {
            InstanteDoAudio(modelo: modelo, instante: nota.start)
                .frame(minHeight: OmuIOSTema.alvoDeToque)
            if editando { edicao } else { leitura }
        }
        .padding(.vertical, OmuIOSTema.Espaco.minimo)
        .contentShape(.rect)
        .contextMenu {
            if modelo.podeEditar {
                Button("Editar", systemImage: "pencil", action: editar)
                Button("Apagar", systemImage: "trash", role: .destructive) { notas.apagar(nota) }
            }
        }
    }

    private var leitura: some View {
        VStack(alignment: .leading, spacing: 2) {
            if nota.critica {
                Label("Importante", systemImage: "exclamationmark.circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(OmuIOSTema.aviso)
            }
            Text(TextoMarcado.montar(
                nota.textoVisivel,
                faixas: modelo.busca.faixas[.nota(nota.id)] ?? [],
                atual: modelo.busca.faixaAtual(em: .nota(nota.id))
            ))
            .font(.body)
            .lineSpacing(3)
            .foregroundStyle(nota.texto.isEmpty ? OmuIOSTema.textoSecundario : OmuIOSTema.texto)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, minHeight: OmuIOSTema.alvoDeToque, alignment: .leading)
        .contentShape(.rect)
        .onTapGesture(perform: editar)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(modelo.podeEditar ? .isButton : [])
        .accessibilityHint(modelo.podeEditar ? "Edita a nota" : "")
        .accessibilityActions {
            if modelo.podeEditar { Button("Apagar nota") { notas.apagar(nota) } }
        }
    }

    private var edicao: some View {
        @Bindable var notas = modelo.notas
        return VStack(alignment: .leading, spacing: OmuIOSTema.Espaco.curto) {
            TextField("Nota", text: $notas.textoEmEdicao, axis: .vertical)
                .font(.body)
                .lineLimit(1...8)
                .focused($campo, equals: .edicao(nota.id))
                .padding(.horizontal, OmuIOSTema.Espaco.medio)
                .padding(.vertical, 10)
                .background(OmuIOSTema.superficieSuave, in: .rect(cornerRadius: OmuIOSTema.Raio.controle))
            HStack(spacing: OmuIOSTema.Espaco.curto) {
                Button("Salvar") { campo = nil; notas.confirmarEdicao() }
                    .buttonStyle(.omuSecundario)
                Button("Apagar nota", role: .destructive) { campo = nil; notas.apagar(nota) }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(OmuIOSTema.perigo)
                    .padding(.horizontal, OmuIOSTema.Espaco.medio)
                    .frame(minHeight: OmuIOSTema.alvoDeToque)
                    .contentShape(.rect)
            }
        }
        .padding(.vertical, 2)
    }

    private func editar() {
        guard modelo.podeEditar else { return }
        notas.editar(nota)
        // Depois do redesenho: o campo ainda não existe.
        Task { campo = .edicao(nota.id) }
    }
}
