import SwiftUI
import UniformTypeIdentifiers

struct MidiaDaConversaView: View {
    let anexos: [AnexoDeMidiaDaConversa]
    let aoAdicionar: () -> Void
    /// Arrastar do Finder direto para o cartão tracejado — um print recém tirado para a área de
    /// trabalho, um PDF, o que for — sem precisar abrir o painel de arquivos primeiro.
    let aoSoltarArquivos: ([URL]) -> Void
    let aoAbrir: (AnexoDeMidiaDaConversa) -> Void
    let aoRemover: (AnexoDeMidiaDaConversa) -> Void
    /// Só os itens desta conversa. A lixeira geral, na barra do app, mostra os
    /// de todas — aqui interessa desfazer o que acabou de acontecer nesta tela.
    let naLixeira: [MidiaNaLixeira]
    let aoRestaurar: (MidiaNaLixeira) -> Void
    let aoApagarDeVez: (MidiaNaLixeira) -> Void

    /// O realce confirma que o cartão aceita o item arrastado.
    @State private var recebendoArraste = false

    var body: some View {
        // Em janela estreita a coluna lateral roubaria a largura de um cartão
        // inteiro; aí ela volta a ser uma faixa acima da grade.
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: PapagaioTema.Espaco.secao) {
                grade
                resumoDaMidia
            }

            VStack(alignment: .leading, spacing: PapagaioTema.Espaco.medio) {
                resumoDaMidia
                    .frame(maxWidth: .infinity, alignment: .leading)
                grade
            }
        }
    }

    private var grade: some View {
        VStack(alignment: .leading, spacing: PapagaioTema.Espaco.secao) {
            // O nome da aba e o cartão de mídia já identificam a página. Colunas adaptativas sem teto
            // preenchem a linha e evitam sobra lateral.
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 270), spacing: PapagaioTema.Espaco.largo, alignment: .top)],
                spacing: PapagaioTema.Espaco.largo
            ) {
                // `CartaoNovaConversa`, que arrasta áudio para a biblioteca, segue o mesmo molde: o clique
                // vira `.onTapGesture` sobre uma view comum, não um `Button` .
                VStack(spacing: PapagaioTema.Espaco.medio) {
                    Image(systemName: recebendoArraste ? "arrow.down.circle.fill" : "plus")
                        .font(.system(size: 24, weight: .medium))
                        .foregroundStyle(recebendoArraste ? PapagaioTema.destaqueEscuro : PapagaioTema.textoSecundario)
                        .frame(width: 54, height: 54)
                        .background(recebendoArraste ? PapagaioTema.destaqueSuave : PapagaioTema.superficieSuave, in: Circle())

                    VStack(spacing: PapagaioTema.Espaco.minimo) {
                        Text(recebendoArraste ? "Soltar para adicionar".localized : "Adicionar mídia".localized)
                            .font(.headline.weight(.semibold))
                            .foregroundStyle(PapagaioTema.texto)
                        Text("Foto, vídeo, áudio ou arquivo".localized)
                            .font(.callout.weight(.medium))
                            .foregroundStyle(PapagaioTema.textoSecundario)
                        Text("Clique ou arraste do Finder".localized)
                            .font(.caption)
                            .foregroundStyle(PapagaioTema.textoSecundario.opacity(0.8))
                    }
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, PapagaioTema.Espaco.largo)
                }
                // Só `minHeight`, sem `maxHeight`: `CartaoDeAnexoDeMidia` (o vizinho na grade) cresce além
                // de 318pt quando o nome do anexo ou os selos precisam de mais espaço.
                .frame(maxWidth: .infinity, minHeight: 318, maxHeight: .infinity)
                .background(
                    recebendoArraste ? PapagaioTema.destaque.opacity(0.12) : PapagaioTema.superficie.opacity(0.28),
                    in: RoundedRectangle(cornerRadius: PapagaioTema.raioDeCard, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: PapagaioTema.raioDeCard, style: .continuous)
                        .stroke(
                            recebendoArraste ? PapagaioTema.destaque : PapagaioTema.borda,
                            style: StrokeStyle(lineWidth: recebendoArraste ? 3 : 2, dash: [7, 6])
                        )
                }
                .contentShape(Rectangle())
                .onTapGesture(perform: aoAdicionar)
                .help("Adicionar mídia".localized)
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("Adicionar mídia".localized)
                .accessibilityHint("Foto, vídeo, áudio ou arquivo. Também aceita arrastar do Finder.".localized)
                // O cartão aceita qualquer extensão. onDrop permite receber bytes de imagens de apps que
                // não fornecem uma URL Transferable.
                .onDrop(
                    of: Self.tiposAceitos,
                    isTargeted: Binding(
                        get: { recebendoArraste },
                        set: { novo in withAnimation(.snappy(duration: 0.16)) { recebendoArraste = novo } }
                    )
                ) { provedores in
                    guard !provedores.isEmpty else { return false }
                    provedores.forEach(carregar)
                    return true
                }

                ForEach(anexos) { anexo in
                    CartaoDeAnexoDeMidia(
                        anexo: anexo,
                        aoAbrir: { aoAbrir(anexo) },
                        aoRemover: { aoRemover(anexo) }
                    )
                }

                // O removido continua na grade, apagado, com restaurar e apagar de vez.
                ForEach(naLixeira) { item in
                    CartaoDeMidiaRemovida(
                        item: item,
                        aoRestaurar: { aoRestaurar(item) },
                        aoApagarDeVez: { aoApagarDeVez(item) }
                    )
                }
            }
            .animation(.snappy(duration: 0.22), value: naLixeira)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Contagem, ajuda e lixeira numa linha só, ao lado dos cartões. A explicação virou botão: é texto
    /// que se lê uma vez e depois só ocupa espaço.
    private var resumoDaMidia: some View {
        HStack(spacing: PapagaioTema.Espaco.curto) {
            // O "i" mora dentro da pastilha: solto ao lado, virava um terceiro
            // objeto na linha para dizer algo sobre o primeiro.
            HStack(spacing: PapagaioTema.Espaco.curto) {
                Text(anexos.count == 1 ? "1 arquivo".localized : "%d arquivos".localized(anexos.count))
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                    .fixedSize(horizontal: true, vertical: false)
                Text(tamanhoTotal)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                    .fixedSize(horizontal: true, vertical: false)
                botaoDeAjuda
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(PapagaioTema.textoSecundario)
            .padding(.leading, PapagaioTema.Espaco.medio)
            .padding(.trailing, PapagaioTema.Espaco.minimo)
            .frame(height: PapagaioTema.Altura.compacta)
            .background(PapagaioTema.superficieSuave, in: Capsule())
        }
        .fixedSize()
    }

    private var botaoDeAjuda: some View {
        BotaoDeAjudaPapagaio(
            texto: "Fotos, vídeos, áudios, documentos e anexos salvos nesta conversa.".localized,
            ajuda: "O que cabe nesta aba".localized,
            largura: 280
        )
    }

    private var tamanhoTotal: String {
        formatoDeBytes(anexos.reduce(0) { $0 + $1.tamanho })
    }

    /// Aceita dados de outros apps, inclusive imagens ou mídia que não tenham uma URL de arquivo.
    private static let tiposAceitos: [UTType] = [.fileURL, .image, .pdf, .movie, .audio, .data]

    /// Resolve um item arrastado e entrega para `aoSoltarArquivos` assim que pronto. Duas rotas, nesta ordem:
    /// 1.
    private func carregar(_ provedor: NSItemProvider) {
        if provedor.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            provedor.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                // O item costuma chegar como `Data` (a URL codificada), não
                // como `URL` direto — jeito clássico de arrasto no macOS.
                let url: URL? = if let dados = item as? Data {
                    URL(dataRepresentation: dados, relativeTo: nil)
                } else {
                    item as? URL
                }
                guard let url else { return }
                DispatchQueue.main.async { aoSoltarArquivos([url]) }
            }
            return
        }

        guard let tipo = Self.tiposAceitos.first(where: { provedor.hasItemConformingToTypeIdentifier($0.identifier) })
        else { return }

        // Preserve um nome legível no temporário, pois o cartão exibe seu lastPathComponent.
        let nome = Self.nomeParaArquivoSemOrigem(sugerido: provedor.suggestedName, tipo: tipo)

        provedor.loadDataRepresentation(forTypeIdentifier: tipo.identifier) { dados, _ in
            guard let dados else { return }
            let destino = FileManager.default.temporaryDirectory
                .appendingPathComponent(nome)
            do {
                try dados.write(to: destino)
            } catch {
                return
            }
            DispatchQueue.main.async { aoSoltarArquivos([destino]) }
        }
    }

    /// Um nome de arquivo legível para algo que chegou sem URL própria — uma imagem colada de dentro de
    /// uma página web, por exemplo.
    private static func nomeParaArquivoSemOrigem(sugerido: String?, tipo: UTType) -> String {
        let extensao = tipo.preferredFilenameExtension ?? "dat"

        if let sugerido, !sugerido.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let url = URL(fileURLWithPath: sugerido)
            return url.pathExtension.isEmpty
                ? url.appendingPathExtension(extensao).lastPathComponent
                : url.lastPathComponent
        }

        let rotulo: String
        if tipo.conforms(to: .image) {
            rotulo = "Imagem colada".localized
        } else if tipo.conforms(to: .pdf) {
            rotulo = "PDF colado".localized
        } else if tipo.conforms(to: .movie) {
            rotulo = "Vídeo colado".localized
        } else if tipo.conforms(to: .audio) {
            rotulo = "Áudio colado".localized
        } else {
            rotulo = "Arquivo colado".localized
        }

        let formatador = DateFormatter()
        // Sem barra nem dois-pontos: os dois quebram nome de arquivo no Finder — "HH.mm.ss" no lugar de
        // "HH:mm:ss".
        formatador.dateFormat = "dd-MM-yyyy 'at' HH.mm.ss"
        return "\(rotulo) \(formatador.string(from: Date())).\(extensao)"
    }
}
