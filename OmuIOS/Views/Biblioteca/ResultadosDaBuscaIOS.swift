import PapagaioCore
import SwiftUI

/// O que a busca encontrou: onde foi dito, com o termo marcado, e o caminho
/// até aquele ponto do áudio.
struct ResultadosDaBuscaIOS: View {
    let store: OmuIOSStore
    @Bindable var busca: BuscaDaBibliotecaIOS
    var topo: TopoDaLista?
    var aoTentarDeNovo: () -> Void = {}

    @State private var acoes = AcoesDeConversaIOS()
    @State private var regua = ReguaDeDatas()

    var body: some View {
        Group {
            if busca.falhou {
                ZStack {
                    OmuIOSTema.fundo.ignoresSafeArea()
                    EstadoVazio(
                        titulo: "A busca falhou",
                        mensagem: "Suas conversas continuam guardadas. Tente de novo.",
                        simbolo: "exclamationmark.magnifyingglass"
                    ) {
                        Button("Tentar de novo", action: aoTentarDeNovo).buttonStyle(.omuSecundario)
                    }
                }
            } else if busca.demorando, busca.resultado?.termo != busca.termo {
                EsqueletoDaListaIOS()
            } else if let resultado = busca.resultado {
                let pastas = pastasQueCasam(com: resultado.termo)
                if resultado.achados.isEmpty, pastas.isEmpty {
                    BuscaSemResultadoIOS(
                        termo: resultado.termo, nomeDaEquipe: store.equipes.espacoAtivo?.nome,
                        semTranscricao: store.cartoesVisiveis.count { !$0.foiTranscrita }
                    ) { busca.texto = $0 }
                } else {
                    lista(resultado, pastas: pastas)
                }
            } else {
                OmuIOSTema.fundo.ignoresSafeArea()
            }
        }
        .folhasDasAcoes(acoes, store: store)
        .onReceive(ViradaDoDia.avisos) { _ in regua = ReguaDeDatas() }
    }

    private func lista(_ resultado: BuscaDaBibliotecaIOS.Resultado, pastas: [String]) -> some View {
        List {
            if !pastas.isEmpty {
                Section {
                    ForEach(pastas, id: \.self) { nome in
                        NavigationLink(value: DestinoIOS.pasta(nome)) {
                            LinhaDaPastaIOS(
                                nome: nome, simbolo: "folder.fill", termo: resultado.termo,
                                quantidade: store.pastas.conversas(em: nome, de: store.biblioteca.cartoes).count
                            )
                        }
                        .linhaOmu()
                    }
                } header: {
                    CabecalhoDeSecaoIOS(pastas.count == 1 ? "Pasta" : "Pastas")
                }
            }
            if !resultado.achados.isEmpty {
                Section {
                    ForEach(resultado.achados) { achado in
                        NavigationLink(
                            value: DestinoIOS.conversa(
                                achado.id, foco: FocoNaConversa(achado, termo: resultado.termo)
                            )
                        ) {
                            LinhaDoAchadoIOS(
                                achado: achado, termo: resultado.termo, regua: regua,
                                pasta: store.emEquipe ? nil : store.pastas.pasta(de: achado.id)
                            )
                        }
                        .navigationLinkIndicatorVisibility(.hidden)
                        .linhaOmu()
                        .gestosDaConversa(achado.cartao, store: store, acoes: acoes)
                    }
                } header: {
                    CabecalhoDeSecaoIOS(
                        resultado.achados.count == 1 ? "1 conversa" : "\(resultado.achados.count) conversas"
                    )
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(OmuIOSTema.Espaco.largo)
        .margensDaLista()
        .fundoOmu()
        .folgaDoRodape()
        .acompanhaOTopo(topo)
        .scrollDismissesKeyboard(.immediately)
    }

    private func pastasQueCasam(com termo: String) -> [String] {
        guard !store.emEquipe else { return [] }
        return store.pastas.nomes.filter { BuscaDeConversas.intervalo(de: termo, em: $0) != nil }
    }
}

/// Um resultado: a conversa em cima; embaixo, o que foi dito e onde.
struct LinhaDoAchadoIOS: View {
    let achado: AchadoDaBusca
    let termo: String
    let regua: ReguaDeDatas
    let pasta: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(achado.cartao.titulo, destacando: achado.tituloCasa ? termo : "")
                .font(.headline)
                .foregroundStyle(OmuIOSTema.texto)
                .fixedSize(horizontal: false, vertical: true)
            MetadadosDaConversaIOS(
                quando: regua.quando(achado.cartao.criadoEm),
                duracao: achado.origem == .titulo ? FormatadorDeTempoIOS.duracao(achado.cartao.duracao) : nil,
                pasta: pasta
            )
            .padding(.top, OmuIOSTema.Espaco.minimo)
            if achado.origem != .titulo {
                trecho.padding(.top, 10)
            }
        }
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        // Sem isto, o traço entre as linhas começa no texto da origem.
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(achado.cartao.titulo)
        .accessibilityValue(valorFalado)
        .accessibilityHint(achado.inicio == nil ? "" : "Abre neste ponto da conversa")
    }

    /// O que foi dito, como uma citação: a barra ao lado separa a fala da
    /// pessoa do que é do app.
    private var trecho: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(recorte, destacando: termo)
                .font(.subheadline)
                .foregroundStyle(OmuIOSTema.texto)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                Label(origem, systemImage: simbolo)
                    .foregroundStyle(OmuIOSTema.destaqueEscuro)
                    .fontWeight(.semibold)
                if let outras = Self.outrasFalas(achado) {
                    Text(outras).foregroundStyle(OmuIOSTema.textoSecundario)
                }
            }
            .font(.system(.footnote, design: .rounded))
            .monospacedDigit()
            .labelIconToTitleSpacing(5)
        }
        .padding(.leading, OmuIOSTema.Espaco.medio)
        .overlay(alignment: .leading) {
            Capsule().fill(OmuIOSTema.destaque).frame(width: 3)
        }
    }

    /// Mais curto que o do núcleo: em três linhas, o termo está sempre à vista.
    private var recorte: String {
        BuscaDeConversas.recorte(achado.texto, em: termo, limite: 120) ?? achado.texto
    }

    private var origem: String {
        let tempo = achado.inicio.map(FormatadorDeTempoIOS.relogio)
        return switch achado.origem {
        case .fala: tempo.map { "Dito em \($0)" } ?? "Dito na conversa"
        case .nota: tempo.map { "Nota em \($0)" } ?? "Nota"
        case .resumo: "Resumo"
        case .titulo: "Título"
        }
    }

    private var simbolo: String {
        switch achado.origem {
        case .fala: "waveform"
        case .nota: "pencil.line"
        case .resumo: "text.alignleft"
        case .titulo: "textformat"
        }
    }

    /// As outras falas com o termo, além da que aparece.
    static func outrasFalas(_ achado: AchadoDaBusca) -> String? {
        let outras = achado.falasComTermo - (achado.origem == .fala ? 1 : 0)
        guard outras > 0 else { return nil }
        return outras == 1 ? "+1 fala" : "+\(outras) falas"
    }

    var valorFalado: String {
        var partes: [String] = []
        let falado = achado.inicio.map(FormatadorDeTempoIOS.falado)
        switch achado.origem {
        case .fala: partes.append(falado.map { "Dito em \($0): \(recorte)" } ?? "Dito: \(recorte)")
        case .nota: partes.append(falado.map { "Nota em \($0): \(recorte)" } ?? "Nota: \(recorte)")
        case .resumo: partes.append("No resumo: \(recorte)")
        case .titulo: break
        }
        if let outras = Self.outrasFalas(achado) {
            partes.append(outras.replacingOccurrences(of: "+", with: "e em mais "))
        }
        partes.append(regua.quandoFalado(achado.cartao.criadoEm))
        if let pasta { partes.append("pasta \(pasta)") }
        return partes.joined(separator: ", ")
    }
}

/// Linhas-fantasma no formato das de verdade, para a troca não pular.
struct EsqueletoDaListaIOS: View {
    var linhas = 4

    var body: some View {
        List {
            Section {
                ForEach(0..<linhas, id: \.self) { _ in
                    Esqueleto(linhas: 3)
                        .padding(.vertical, OmuIOSTema.Espaco.curto)
                        .linhaOmu()
                }
            }
        }
        .listStyle(.insetGrouped)
        .margensDaLista()
        .fundoOmu()
        .scrollDisabled(true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Carregando")
    }
}
