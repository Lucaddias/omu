import SwiftUI

enum CodigoDeEquipeNosAjustes {
    static let comprimento = 6

    static func normalizar(_ texto: String) -> String {
        ServicoDeEquipesCloudKit.normalizar(texto)
    }

    static func completo(_ codigo: String) -> Bool {
        codigo.count == comprimento && codigo == normalizar(codigo)
    }
}

struct ConviteDeEquipeNosAjustes: View {
    let entrar: (String) async -> String?
    let avisos: AvisosIOS

    @Environment(\.dismiss) private var fechar
    @Environment(\.dynamicTypeSize) private var tamanho
    @FocusState private var campoAtivo: Bool
    @State private var codigo: String
    @State private var enviando: Bool
    @State private var erro: String?

    init(
        entrar: @escaping (String) async -> String?, avisos: AvisosIOS,
        codigoInicial: String = "", verificando: Bool = false, erroInicial: String? = nil
    ) {
        self.entrar = entrar
        self.avisos = avisos
        _codigo = State(initialValue: codigoInicial)
        _enviando = State(initialValue: verificando)
        _erro = State(initialValue: erroInicial)
    }

    var body: some View {
        NavigationStack {
            TelaDeAjustes {
                ExplicacaoDeAjustes("Peça a quem administra a equipe o código de seis caracteres.")
                VStack(alignment: .leading, spacing: OmuIOSTema.Espaco.medio) {
                    campoDeCodigo
                    if let erro { ExplicacaoDeAjustes(erro, erro: true).accessibilityIdentifier("erro-codigo-equipe") }
                    if enviando {
                        ProgressView("Verificando o código…")
                    } else {
                        PasteButton(payloadType: String.self) { textos in
                            if let texto = textos.first { receber(texto) }
                        }
                        .buttonBorderShape(.capsule)
                        .frame(minHeight: OmuIOSTema.alvoDeToque)
                        .accessibilityLabel("Colar código")
                    }
                }
                .padding(OmuIOSTema.Espaco.largo)
                .cartaoOmu()
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                RodapeDosAjustes {
                    Button(erro == nil ? "Entrar" : "Tentar de novo", action: enviar)
                        .buttonStyle(.omuPrincipal(larguraTotal: true))
                        .disabled(enviando || !CodigoDeEquipeNosAjustes.completo(codigo))
                        .accessibilityIdentifier("enviar-codigo-equipe")
                }
            }
            .navigationTitle("Entrar numa equipe")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fechar") { fechar() }.disabled(enviando)
                }
            }
        }
        .interactiveDismissDisabled(enviando)
        .tint(OmuIOSTema.destaqueEscuro)
        .fundoOmu()
        .linhaOmu()
        .presentationBackground(OmuIOSTema.fundo)
        .comAvisos(avisos)
    }

    private var campoDeCodigo: some View {
        let caracteres = Array(codigo)
        return ZStack {
            if !tamanho.isAccessibilitySize {
                HStack(spacing: OmuIOSTema.Espaco.minimo) {
                    ForEach(0..<CodigoDeEquipeNosAjustes.comprimento, id: \.self) { indice in
                        let atual = campoAtivo && indice == caracteres.count
                        Text(indice < caracteres.count ? String(caracteres[indice]) : "–")
                            .font(.title3.monospaced().weight(.semibold))
                            .foregroundStyle(indice < caracteres.count ? OmuIOSTema.texto : OmuIOSTema.textoSecundario)
                            .frame(maxWidth: .infinity, minHeight: OmuIOSTema.alvoDeToque)
                            .background(atual ? OmuIOSTema.destaqueSuave : OmuIOSTema.fundo,
                                        in: RoundedRectangle(cornerRadius: OmuIOSTema.Raio.controle))
                    }
                }
                .accessibilityHidden(true)
                .allowsHitTesting(false)
            }
            TextField(
                "Código da equipe", text: Binding(get: { codigo }, set: { receber($0) }),
                prompt: Text("Código da equipe")
                    .foregroundStyle(tamanho.isAccessibilitySize ? OmuIOSTema.textoSecundario : .clear)
            )
            .font(.body.monospaced())
            .foregroundStyle(tamanho.isAccessibilitySize ? OmuIOSTema.texto : .clear)
            .tint(tamanho.isAccessibilitySize ? OmuIOSTema.destaqueEscuro : .clear)
            .padding(.horizontal, OmuIOSTema.Espaco.curto)
            .frame(minHeight: OmuIOSTema.alvoDeToque)
            .focused($campoAtivo)
            .textInputAutocapitalization(.characters)
            .autocorrectionDisabled()
            .keyboardType(.asciiCapable)
            .submitLabel(.go)
            .onSubmit(enviar)
            .disabled(enviando)
            .accessibilityLabel("Código da equipe, seis caracteres")
            .accessibilityIdentifier("codigo-equipe")
        }
        .background(OmuIOSTema.fundo, in: RoundedRectangle(cornerRadius: OmuIOSTema.Raio.controle))
    }

    private func receber(_ texto: String) {
        guard !enviando else { return }
        let novo = CodigoDeEquipeNosAjustes.normalizar(texto)
        if novo.count > CodigoDeEquipeNosAjustes.comprimento {
            codigo = ""
            mensagemDeErro("O código tem seis caracteres. Confira o que você colou.")
        } else if novo != codigo {
            codigo = novo
            erro = nil
            if CodigoDeEquipeNosAjustes.completo(novo) { enviar() }
        }
    }

    private func enviar() {
        guard !enviando, CodigoDeEquipeNosAjustes.completo(codigo) else { return }
        let tentativa = codigo
        enviando = true
        erro = nil
        campoAtivo = false
        Task {
            let falha = await entrar(tentativa)
            enviando = false
            if let falha {
                mensagemDeErro(falha)
            } else {
                fechar()
            }
        }
    }

    private func mensagemDeErro(_ mensagem: String) {
        erro = mensagem
        AccessibilityNotification.Announcement(mensagem).post()
    }
}
