import PapagaioCore
import SwiftUI

/// O campo no alto e, embaixo, as notas na ordem do áudio.
struct SecaoDasNotas<Acessorio: View>: View {
    let modelo: ModeloDoDetalhe
    /// Ao lado do campo: no Mac, o microfone para ditar.
    @ViewBuilder let acessorio: Acessorio

    @FocusState private var campo: CampoDasNotas?

    private var notas: NotasDoDetalhe { modelo.notas }

    var body: some View {
        VStack(alignment: .leading, spacing: OmuTema.Espaco.medio) {
            if modelo.podeEditar {
                CampoDeNota(modelo: modelo, campo: $campo) { acessorio }
            } else {
                Label("Conversa da equipe: as notas são feitas no Ōmu do Mac.", systemImage: "lock")
                    .font(OmuTema.Tipo.nota)
                    .foregroundStyle(OmuTema.textoSecundario)
            }
            if !notas.carregadas {
                Esqueleto(linhas: 3).padding(.top, OmuTema.Espaco.curto)
            } else if notas.lista.isEmpty {
                vazio
            } else {
                if !notas.etiquetas.isEmpty { EtiquetasDasNotas(notas: notas) }
                lista
            }
        }
        .paginaDoDetalhe()
        .animation(OmuTema.Movimento.padrao, value: notas.visiveis.map(\.id))
        .onAppear { if notas.instanteDoRascunho != nil { campo = .nova } }
        .onChange(of: campo) { antes, agora in
            if case .edicao = antes, agora != antes { notas.confirmarEdicao() }
            if agora == .nova { modelo.rolar(ate: .topoDaSecao, animada: true) }
        }
    }

    private var lista: some View {
        VStack(spacing: 0) {
            ForEach(notas.visiveis) { nota in
                LinhaDaNota(modelo: modelo, nota: nota, campo: $campo)
                    .id(nota.id)
                    .transition(.opacity)
                if nota.id != notas.visiveis.last?.id {
                    OmuTema.borda.opacity(0.5).frame(height: 0.5)
                }
            }
        }
    }

    private var vazio: some View {
        Text(
            Plataforma.comTeclado
                ? "Cada nota fica presa ao ponto do áudio em que você começou a escrever. ⏎ guarda; vazio, marca o momento.".localized
                : "Cada nota fica presa ao ponto do áudio em que você começou a escrever. Depois, tocar no tempo leva de volta para lá.".localized
        )
            .font(OmuTema.Tipo.apoio)
            .foregroundStyle(OmuTema.textoSecundario)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, OmuTema.Espaco.minimo)
    }
}

extension SecaoDasNotas where Acessorio == EmptyView {
    init(modelo: ModeloDoDetalhe) {
        self.init(modelo: modelo) { EmptyView() }
    }
}

enum CampoDasNotas: Hashable { case nova, edicao(UUID) }

/// Um toque mostra só as notas com aquela etiqueta; outro, todas.
private struct EtiquetasDasNotas: View {
    let notas: NotasDoDetalhe

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: OmuTema.Espaco.curto) {
                ForEach(notas.etiquetas, id: \.self) { nome in
                    let ativa = notas.etiqueta == nome
                    Button("#\(nome)") { notas.etiqueta = ativa ? nil : nome }
                        .buttonStyle(.plain)
                        .font(OmuTema.Tipo.nota.weight(.semibold))
                        .foregroundStyle(ativa ? OmuTema.textoSobrePrimario : OmuTema.destaqueEscuro)
                        .padding(.horizontal, OmuTema.Espaco.medio)
                        .padding(.vertical, 5)
                        .background(ativa ? OmuTema.preenchimentoPrimario : OmuTema.destaqueSuave, in: Capsule())
                        .frame(minHeight: OmuTema.alvoDeToque)
                        .contentShape(.rect)
                        .accessibilityAddTraits(ativa ? .isSelected : [])
                }
            }
        }
        .scrollIndicators(.never)
    }
}

/// "Anotar em 01:20". O tempo acompanha o áudio até o primeiro caractere, e aí
/// fica parado: é dele que a nota fala.
private struct CampoDeNota<Acessorio: View>: View {
    let modelo: ModeloDoDetalhe
    @FocusState.Binding var campo: CampoDasNotas?
    @ViewBuilder let acessorio: Acessorio

    private var notas: NotasDoDetalhe { modelo.notas }

    var body: some View {
        @Bindable var notas = modelo.notas
        VStack(alignment: .leading, spacing: OmuTema.Espaco.minimo) {
            HStack {
                InstanteDaNota(modelo: modelo)
                Spacer(minLength: 0)
                acessorio
            }
            TextField(
                "Nota", text: $notas.rascunho,
                prompt: Text("Escreva o que importa").foregroundStyle(OmuTema.textoSecundario), axis: .vertical
            )
                .textFieldStyle(.plain)
                .font(OmuTema.Tipo.leitura)
                .lineLimit(1...6)
                .focused($campo, equals: .nova)
                .accessibilityLabel("Nova nota")
                .frame(minHeight: OmuTema.alvoDeToque, alignment: .leading)
                #if os(macOS)
                .onSubmit {
                    if notas.guardarRascunho() == nil { notas.marcarMomento() }
                    campo = .nova
                }
                #endif
            #if os(iOS)
            // No teclado do Mac, ⏎ guarda.
            if !notas.rascunhoVazio {
                Button("Guardar nota") { notas.guardarRascunho() }
                    .buttonStyle(.omuPrincipal(larguraTotal: true))
                    .padding(.top, OmuTema.Espaco.minimo)
                    .transition(.opacity)
            }
            #endif
        }
        .padding(.horizontal, OmuTema.Espaco.largo)
        .padding(.top, OmuTema.Espaco.medio)
        .padding(.bottom, notas.rascunhoVazio || Plataforma.comTeclado ? OmuTema.Espaco.minimo : OmuTema.Espaco.medio)
        .background(OmuTema.superficieSuave, in: .rect(cornerRadius: OmuTema.Raio.cartao))
        .contentShape(.rect)
        .onTapGesture { campo = .nova }
        .animation(OmuTema.Movimento.rapido, value: notas.rascunhoVazio)
    }
}

/// À parte porque muda a cada segundo com o áudio correndo.
private struct InstanteDaNota: View {
    let modelo: ModeloDoDetalhe

    var body: some View {
        let instante = modelo.notas.instanteDoRascunho ?? TimeInterval(modelo.escuta.segundo)
        Label {
            Text("Anotar em \(FormatadorDeTempo.relogio(instante))").monospacedDigit()
        } icon: {
            Image(systemName: modelo.notas.instanteDoRascunho == nil ? "bookmark" : "bookmark.fill")
        }
        .font(OmuTema.Tipo.relogio.weight(.semibold))
        .foregroundStyle(OmuTema.destaqueEscuro)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Anotar em \(FormatadorDeTempo.falado(instante))")
    }
}

private struct LinhaDaNota: View {
    let modelo: ModeloDoDetalhe
    let nota: NotaDaConversa
    @FocusState.Binding var campo: CampoDasNotas?

    @Environment(\.dynamicTypeSize) private var tamanhoDoTexto
    private var notas: NotasDoDetalhe { modelo.notas }
    private var editando: Bool { notas.emEdicao == nota.id }

    var body: some View {
        let disposicao = tamanhoDoTexto.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(alignment: .top, spacing: OmuTema.Espaco.medio))
        disposicao {
            InstanteDoAudio(modelo: modelo, instante: nota.start)
                .frame(minHeight: OmuTema.alvoDeToque)
            if editando { edicao } else { leitura }
        }
        .padding(.vertical, OmuTema.Espaco.minimo)
        .contentShape(.rect)
        .contextMenu {
            if modelo.podeEditar {
                Button("Editar", systemImage: "pencil", action: editar)
                Button("Apagar", systemImage: "trash", role: .destructive) { notas.apagar(nota) }
            }
        }
    }

    /// Negrito e links aparecem como tal, menos durante a busca: ela marca o texto como foi escrito.
    private var texto: AttributedString {
        let faixas = modelo.busca.faixas[.nota(nota.id)] ?? []
        if faixas.isEmpty, let formatado = try? AttributedString(
            markdown: nota.textoVisivel, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) { return formatado }
        return TextoMarcado.montar(nota.textoVisivel, faixas: faixas, atual: modelo.busca.faixaAtual(em: .nota(nota.id)))
    }

    private var leitura: some View {
        VStack(alignment: .leading, spacing: 2) {
            if nota.critica {
                Label("Importante", systemImage: "exclamationmark.circle.fill")
                    .font(OmuTema.Tipo.selo.weight(.semibold))
                    .foregroundStyle(OmuTema.aviso)
            }
            Text(texto)
            .font(OmuTema.Tipo.leitura)
            .lineSpacing(3)
            .foregroundStyle(nota.semTexto ? OmuTema.textoSecundario : OmuTema.texto)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, minHeight: OmuTema.alvoDeToque, alignment: .leading)
        .contentShape(.rect)
        .onTapGesture(perform: editar)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(modelo.podeEditar ? .isButton : [])
        .accessibilityHint(modelo.podeEditar ? "Edita a nota".localized : "")
        .accessibilityActions {
            if modelo.podeEditar { Button("Apagar nota") { notas.apagar(nota) } }
        }
    }

    private var edicao: some View {
        @Bindable var notas = modelo.notas
        return VStack(alignment: .leading, spacing: OmuTema.Espaco.curto) {
            TextField("Nota", text: $notas.textoEmEdicao, axis: .vertical)
                .textFieldStyle(.plain)
                .font(OmuTema.Tipo.leitura)
                .lineLimit(1...8)
                .focused($campo, equals: .edicao(nota.id))
                #if os(macOS)
                .onSubmit { campo = nil; notas.confirmarEdicao() }
                #endif
                .padding(.horizontal, OmuTema.Espaco.medio)
                .padding(.vertical, 10)
                .background(OmuTema.superficieSuave, in: .rect(cornerRadius: OmuTema.Raio.controle))
            HStack(spacing: OmuTema.Espaco.curto) {
                Button("Salvar") { campo = nil; notas.confirmarEdicao() }
                    .buttonStyle(.omuSecundario)
                Button("Apagar nota", role: .destructive) { campo = nil; notas.apagar(nota) }
                    .buttonStyle(.plain)
                    .font(OmuTema.Tipo.apoio.weight(.semibold))
                    .foregroundStyle(OmuTema.perigo)
                    .padding(.horizontal, OmuTema.Espaco.medio)
                    .frame(minHeight: OmuTema.alvoDeToque)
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
