import PapagaioCore
import QuickLook
import SwiftUI

/// Os anexos de todas as conversas num lugar só, do mais novo para o mais antigo.
struct PaginaDeMidias: View {
    let loja: LojaDoMac
    let aoAbrirConversa: (ArquivoID) -> Void

    @State private var midias: [MidiaDaBiblioteca]?
    @State private var termo = ""
    @State private var tipo: String?
    /// Vazio: de todas as conversas.
    @State private var conversas: Set<ArquivoID> = []
    @State private var vendo: URL?
    @State private var recarga = 0

    private struct EntradaDeLeitura: Sendable {
        let arquivo: Arquivo
        let titulo: String
    }

    private struct ChaveDeMidias: Equatable {
        let ids: [ArquivoID]
        let recarga: Int
    }

    private struct MidiaDaBiblioteca: Identifiable, Sendable {
        let arquivo: Arquivo
        let conversa: String
        let anexo: AnexoDeMidiaDaConversa
        var id: String { "\(arquivo.id.rawValue)-\(anexo.id)" }
    }

    private static let tipos = [
        ("Imagem", "Imagens", "photo"), ("Vídeo", "Vídeos", "film"), ("Áudio", "Áudios", "waveform"),
        ("PDF", "PDFs", "doc.richtext"), ("Arquivo", "Outros", "doc"),
    ]

    private var visiveis: [MidiaDaBiblioteca] {
        let procurado = termo.trimmingCharacters(in: .whitespacesAndNewlines)
        return (midias ?? []).filter {
            (tipo == nil || $0.anexo.tipoVisual == tipo)
                && (conversas.isEmpty || conversas.contains($0.arquivo.id))
                && (procurado.isEmpty || $0.anexo.nome.casaComBusca(procurado) || $0.conversa.casaComBusca(procurado))
        }
    }

    var body: some View {
        let visiveis = visiveis
        let temAlguma = midias?.isEmpty == false
        PaginaDoMac(
            titulo: "Mídias".localized,
            subtitulo: temAlguma ? (visiveis.count == 1 ? "1 arquivo".localized : "%d arquivos".localized(visiveis.count)) : nil,
            busca: temAlguma ? $termo : nil
        ) {
            if temAlguma { menuDoFiltro }
        } conteudo: {
            if midias == nil {
                Color.clear
            } else if !temAlguma {
                vazio("Nenhuma mídia ainda".localized, "Fotos, vídeos, PDFs e outros arquivos que você juntar a uma conversa, na aba Mídias dela, aparecem aqui.".localized, "photo.on.rectangle")
            } else if visiveis.isEmpty {
                vazio("Nada com este filtro".localized, "Tente outra palavra, outro tipo ou outra conversa.".localized, "magnifyingglass")
            } else {
                LazyVGrid(columns: GradeDeMidias.colunas, spacing: OmuTema.Espaco.secao) {
                    ForEach(visiveis) { midia in
                        CartaoDeMidia(
                            anexo: midia.anexo, conversa: midia.conversa, aoVer: { vendo = midia.anexo.url },
                            aoAbrirConversa: { aoAbrirConversa(midia.arquivo.id) }, aoApagar: { apagar(midia) }
                        )
                    }
                }
            }
        }
        .quickLookPreview($vendo, in: visiveis.map(\.anexo.url))
        .task(id: ChaveDeMidias(ids: loja.biblioteca.arquivos.map(\.id), recarga: recarga)) {
            await reler()
        }
        .onReceive(NotificationCenter.default.publisher(for: MidiasDaConversa.mudaram).receive(on: RunLoop.main)) { _ in
            recarga += 1
        }
        .onReceive(NotificationCenter.default.publisher(for: PrazoDaLixeira.mudou).receive(on: RunLoop.main)) { _ in
            recarga += 1
        }
    }

    private func vazio(_ titulo: String, _ mensagem: String, _ simbolo: String) -> some View {
        EstadoVazio(titulo: titulo, mensagem: mensagem, simbolo: simbolo).frame(maxWidth: .infinity).padding(.top, 80)
    }

    private var menuDoFiltro: some View {
        let filtrando = tipo != nil || !conversas.isEmpty
        return Menu {
            Picker("Tipo".localized, selection: $tipo) {
                Label("Todos os tipos".localized, systemImage: "square.grid.2x2").tag(String?.none)
                ForEach(Self.tipos, id: \.0) { tipo, nome, simbolo in
                    Label(nome.localized, systemImage: simbolo).tag(Optional(tipo))
                }
            }
            .pickerStyle(.inline)
            Menu("Conversas".localized) {
                ForEach(comMidia, id: \.arquivo.id) { midia in
                    Toggle(midia.conversa, isOn: Binding { conversas.contains(midia.arquivo.id) } set: {
                        if $0 { conversas.insert(midia.arquivo.id) } else { conversas.remove(midia.arquivo.id) }
                    })
                }
            }
            if filtrando {
                Divider()
                Button("Limpar o filtro".localized) { tipo = nil; conversas = [] }
            }
        } label: {
            Label(
                Self.tipos.first { $0.0 == tipo }?.1.localized ?? "Filtrar".localized,
                systemImage: filtrando ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle"
            )
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.omuSecundario)
    }

    /// Uma de cada conversa que tem algo, na ordem da página.
    private var comMidia: [MidiaDaBiblioteca] {
        var vistas: Set<ArquivoID> = []
        return (midias ?? []).filter { vistas.insert($0.arquivo.id).inserted }
    }

    // MARK: - Leitura e mudanças

    private func reler() async {
        let entradas = loja.biblioteca.arquivos.map {
            EntradaDeLeitura(arquivo: $0, titulo: loja.cartao(de: $0).titulo)
        }
        let novas = await Task.detached(priority: .userInitiated) {
            entradas.flatMap { entrada in
                MidiasDaConversa.carregar(entrada.arquivo.id).map {
                    MidiaDaBiblioteca(arquivo: entrada.arquivo, conversa: entrada.titulo, anexo: $0)
                }
            }
            .sorted { $0.anexo.data > $1.anexo.data }
        }.value
        guard !Task.isCancelled else { return }
        if midias == nil {
            midias = novas
        } else {
            withAnimation(OmuTema.Movimento.padrao) { midias = novas }
        }
    }

    private func apagar(_ midia: MidiaDaBiblioteca) {
        let anexo = midia.anexo
        do {
            try LixeiraDeMidia.mover(
                url: anexo.url, nome: anexo.nome, tamanho: anexo.tamanho, tipo: anexo.tipoVisual, daGravacao: false,
                arquivoID: midia.arquivo.id, conversaTitulo: midia.conversa,
                pastaDaConversa: loja.biblioteca.audio(de: midia.arquivo).deletingLastPathComponent(),
                espaco: midia.arquivo.espaco
            ) {
                try MidiasDaConversa.salvar(MidiasDaConversa.carregar(midia.arquivo.id).filter { $0.id != anexo.id }, para: midia.arquivo.id)
            }
        } catch {
            return loja.avisos.erro("Não foi possível remover \"%@\": %@".localized(anexo.nome, error.localizedDescription))
        }
        withAnimation(OmuTema.Movimento.padrao) {
            midias?.removeAll { $0.id == midia.id }
        }
        recarga += 1
        loja.avisar("Anexo apagado".localized, simbolo: "trash.fill") {
            guard let guardado = LixeiraDeMidia.itens(no: midia.arquivo.espaco)
                .first(where: { $0.caminhoOriginal == anexo.url.path })
            else { return }
            if !LixeiraDeMidia.restaurar(guardado) { loja.avisos.erro("Não foi possível restaurar \"%@\".".localized(anexo.nome)) }
            recarga += 1
        }
    }
}
